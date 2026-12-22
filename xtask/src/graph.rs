//! The pull request gate as data. Each step is one program invocation (or one native function),
//! so `--print` can show the plain command and anyone can run it by hand.
//!
//! A `generate` step runs first whenever a selected step reads generated sources and one of the
//! generators they need is stale; the light steps then run in parallel, and beside them the heavy
//! steps one after another, each under the machine wide [`HeavyLock`]. Every step runs as a
//! process in its own group, native steps as `xtask step <name>`, so an interrupt stops everything
//! the step started. Every step writes its output to `.xtask/logs/<step>.log` and its `TestRun` to
//! `.xtask/results/steps/<step>.json`. A step has no time budget of its own: a slow machine is no
//! failure, and CI gives each job one timeout. On failure the terminal shows only the step, why it
//! failed and the last lines of its log.

use std::fs::{self, File};
use std::io::Write;
use std::num::NonZeroU32;
use std::os::fd::AsFd as _;
use std::path::Path;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use anyhow::{Context as _, Result, bail};
use clap::ValueEnum;

use crate::e2e::{Shard, Suite};
use crate::junit;
use crate::lock::{GradleTasks, HeavyLock};
use crate::process::{self, Group};
use crate::results::{self, Attempt, AttemptPolicy, Failure, Outcome, RunEnd, TestCase, TestRun};
use crate::skirout::base::harness::v1::test_run::Runner;
use crate::{
    CommandExt as _, Context, components, database, display, docs, generate, gitops, review,
};

/// How many trailing log lines a failure prints.
const FAILURE_TAIL: usize = 20;

/// A part of the gate that CI runs as one job.
#[derive(Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum Area {
    /// Kotlin services, including the imprint build, tests and ktlint.
    Services,
    /// The seeded realm measurement and the realm's scale gates, minutes on their own; nightly.
    RealmScale,
    /// Backend clippy, unit tests, the component test support crates and the database suites.
    Backend,
    /// The embedded component test suite, every fixture.
    Components,
    /// Skir formatting and the protocol generator's typecheck and tests.
    Protocol,
    /// Flutter analysis of the panel, its testkit and its widgetbook, and the tests of the latter
    /// two.
    Panel,
    /// The panel app's own Flutter tests, as long as the rest of the panel's steps together.
    PanelApp,
    /// Renders and validates every cluster in backend/_clusters.
    Gitops,
    /// Biome, `astro check` and the build of the documentation site.
    Docs,
    /// Project rules on the lines a change added (`cargo xtask review gate`).
    Quality,
    /// The harness itself: clippy, rustfmt and its tests.
    Xtask,
}

impl Area {
    fn name(self) -> &'static str {
        match self {
            Self::Services => "services",
            Self::RealmScale => "realm-scale",
            Self::Backend => "backend",
            Self::Components => "components",
            Self::Protocol => "protocol",
            Self::Panel => "panel",
            Self::PanelApp => "panel-app",
            Self::Gitops => "gitops",
            Self::Docs => "docs",
            Self::Quality => "quality",
            Self::Xtask => "xtask",
        }
    }

    /// The CI job that runs this area in a pull request, or `None` for an area only the nightly
    /// run proves. Each job sets up its own shell and caches first, so the areas that take seconds
    /// share one.
    fn job(self) -> Option<&'static Job> {
        match self {
            Self::Services => Some(&Job {
                name: "services",
                // Flutter writes the Realm's creation fixtures.
                caches: &["gradle", "gradle-outputs", "flutter", "frame-vectors"],
                seeds: false,
                gradle_outputs_from: None,
            }),
            // The two Rust jobs compile what the end to end stacks build: the dependencies of the
            // component workspace (the backend's support tests and the suite; its own crates are
            // primary packages there, so they compile again) and the release wasm components (the
            // suite). The end to end jobs never run on a push, so these fill the compiler cache a
            // pull request's stacks read from its base branch.
            Self::Backend => Some(&Job {
                name: "backend",
                caches: &["frame-vectors", "sccache"],
                seeds: false,
                gradle_outputs_from: None,
            }),
            // It builds the components the stacks start from anyway, so a push's run also builds
            // the stack binary and keeps both.
            Self::Components => Some(&Job {
                name: "components",
                caches: &["sccache"],
                seeds: true,
                gradle_outputs_from: None,
            }),
            // Gradle writes the SDK fixtures the panel embeds; the services check builds the same
            // SDK, so its build cache saves the panel jobs that Gradle build (as the panel suites).
            Self::Panel => Some(&PANEL_JOB),
            // A runner of its own, so the app's tests run beside the rest of the panel's steps.
            Self::PanelApp => Some(&Job {
                name: "panel-app",
                caches: &["gradle", "flutter", "frame-vectors", "gradle-outputs"],
                ..PANEL_JOB
            }),
            Self::Protocol | Self::Gitops | Self::Docs | Self::Quality | Self::Xtask => {
                Some(&Job {
                    name: "fast",
                    caches: &[],
                    seeds: false,
                    gradle_outputs_from: None,
                })
            }
            Self::RealmScale => None,
        }
    }

    /// The path prefixes whose changes this area checks, beyond [`EVERY_AREA`] and what the
    /// generated sources its steps read are written from.
    fn paths(self) -> &'static [&'static str] {
        match self {
            Self::Services => &["services/"],
            // Only the nightly run measures it (see [`Area::job`]).
            Self::RealmScale => &[],
            Self::Backend | Self::Components | Self::Gitops => &["backend/"],
            Self::Panel | Self::PanelApp => &["panel/"],
            Self::Docs => &[DOCS_SITE],
            // The project rules scan every source the other areas check.
            Self::Quality => &[
                "services/",
                "backend/",
                "panel/",
                "rules/",
                "rule-tests/",
                "sgconfig.yml",
            ],
            Self::Xtask => &["commit-scopes.json"],
            // Its inputs are all in EVERY_AREA.
            Self::Protocol => &[],
        }
    }
}

/// The documentation site, whose Markdown is its source rather than documentation of the code.
const DOCS_SITE: &str = "documentation/";

/// Path prefixes whose changes affect every area: the harness, the toolchain, CI, and the
/// protocol and generator whose output every area compiles.
const EVERY_AREA: &[&str] = &[
    "xtask/",
    // Quarantine decides what gates in every area.
    "harness/",
    ".cargo/",
    ".github/",
    "devenv.",
    "nix/",
    "skir-src/",
    "skir.yml",
    "package.json",
    "bun.lock",
    "services/protocol/",
];

/// The job of the panel's analysis and its testkit's and widgetbook's tests.
const PANEL_JOB: Job = Job {
    name: "panel",
    caches: &["gradle", "flutter", "gradle-outputs"],
    seeds: false,
    gradle_outputs_from: Some("check-services"),
};

/// One CI job of the check graph: a runner of its own for one or more areas.
struct Job {
    name: &'static str,
    /// The tool caches its runner restores and saves (`caches` in .github/actions/devenv).
    caches: &'static [&'static str],
    /// Whether a push run of it also builds what the stacks build of their own (`cargo xtask
    /// stack build`) and keeps it in the `cargo-builds` cache, for the end to end jobs of the pull
    /// requests into its branch: those jobs never run on a push, so nothing else fills it there.
    seeds: bool,
    /// The job kind whose Gradle build cache entries it restores, read only, instead of saving
    /// entries of its own (`gradle-outputs-from` in .github/actions/devenv).
    gradle_outputs_from: Option<&'static str>,
}

/// What the services steps read: the Skir types, the SDK and creation fixtures and the frame
/// vectors the messaging tests assemble.
const SERVICES_SOURCES: &[&str] = &[
    "protocol",
    "sdk-fixtures",
    "creation-fixtures",
    "frame-vectors",
];

/// What the backend steps read: the Skir types and the frame vectors the framer is checked
/// against.
const BACKEND_SOURCES: &[&str] = &["protocol", "frame-vectors"];

/// What the panel steps read: the widgetbook's sources, which build on the testkit's, the panel's,
/// the SDK fixtures and the Skir types.
const PANEL_SOURCES: &[&str] = &["panel/widgetbook"];
/// What the panel app's tests read: the testkit's sources, which build on the panel's, the SDK
/// fixtures and the Skir types, and the frame vectors its framing tests read.
const PANEL_APP_SOURCES: &[&str] = &["panel/testkit", "frame-vectors"];
/// How many test files the Flutter suites run at once: one per core of a CI runner. With two, the
/// app's tests alone took 13 minutes there.
const PANEL_TEST_CONCURRENCY: &str = "--concurrency=4";

/// One program invocation in the graph.
pub struct Step {
    pub name: &'static str,
    pub area: Area,
    pub run: Run,
    pub heavy: bool,
    /// The generators whose output it reads, so they run before it, with those they build on.
    pub generates: &'static [&'static str],
    /// The folder, relative to the repository root, below which the step's test tasks write
    /// JUnit XML; its tests become the cases of a second run next to the step's.
    pub junit: Option<&'static str>,
}

pub enum Run {
    /// `program args` in `cwd`, relative to the repository root.
    Program {
        cwd: &'static str,
        program: &'static str,
        args: &'static [&'static str],
    },
    /// Harness code; `describe` is what `--print` shows. Output goes to the step's log.
    Native {
        describe: &'static str,
        run: fn(&Context, &File) -> Result<()>,
    },
    /// The named generators and those they build on, `xtask step generate <generator>...`.
    Generate(Vec<&'static str>),
}

const fn program(
    name: &'static str,
    area: Area,
    cwd: &'static str,
    program: &'static str,
    args: &'static [&'static str],
) -> Step {
    Step {
        name,
        area,
        run: Run::Program { cwd, program, args },
        heavy: false,
        generates: &[],
        junit: None,
    }
}

impl Step {
    /// Compiles or otherwise saturates the machine, so it waits for the heavy lock.
    const fn heavy(mut self) -> Self {
        self.heavy = true;
        self
    }

    const fn junit(mut self, root: &'static str) -> Self {
        self.junit = Some(root);
        self
    }

    const fn reads(mut self, generates: &'static [&'static str]) -> Self {
        self.generates = generates;
        self
    }
}

/// Brings the generated sources `generators` read up to date. Heavy; the graph skips it when
/// every generator they need is current, so a warm run never queues.
fn generate_step(generators: Vec<&'static str>) -> Step {
    Step {
        name: GENERATE,
        area: Area::Protocol,
        run: Run::Generate(generators),
        heavy: true,
        generates: &[],
        junit: None,
    }
}

/// The name of the step that generates sources, `xtask step generate <generator>...`.
const GENERATE: &str = "generate";

pub const CHECKS: &[Step] = &[
    // The root `check` includes the imprint build and every project's ktlintCheck.
    program(
        "services",
        Area::Services,
        "services",
        "./gradlew",
        &["check"],
    )
    .heavy()
    .reads(SERVICES_SOURCES)
    .junit("services"),
    // `:realm:test` leaves the realm measurements out, so they run here alone.
    program(
        "realm-scale",
        Area::RealmScale,
        "services",
        "./gradlew",
        &[":realm:realmScaleTest"],
    )
    .heavy()
    .reads(SERVICES_SOURCES)
    .junit("services/runtime/realm"),
    program(
        "backend:lint",
        Area::Backend,
        "backend",
        "cargo",
        &[
            "clippy",
            "--locked",
            "--workspace",
            "--all-targets",
            "--",
            "-D",
            "warnings",
        ],
    )
    .heavy()
    .reads(BACKEND_SOURCES),
    program(
        "backend:test",
        Area::Backend,
        "backend",
        "cargo",
        &["test", "--locked", "--workspace", "--no-fail-fast"],
    )
    .heavy()
    .reads(BACKEND_SOURCES),
    // The component test framework is its own workspace; its suite crate is the `components` area.
    program(
        "backend:support",
        Area::Backend,
        "backend",
        "cargo",
        &[
            "test",
            "--locked",
            "--manifest-path",
            "tests/component/Cargo.toml",
            "--workspace",
            "--exclude",
            "typewriter-component-tests",
            "--no-fail-fast",
        ],
    )
    .heavy()
    .reads(BACKEND_SOURCES),
    // Light and independent of generated sources: a server starts, the suites take seconds.
    Step {
        name: "backend:database",
        area: Area::Backend,
        run: Run::Native {
            describe: database::DESCRIBE,
            run: database::step,
        },
        heavy: false,
        generates: &[],
        junit: None,
    },
    Step {
        name: "components",
        area: Area::Components,
        run: Run::Native {
            describe: components::DESCRIBE,
            run: components::step,
        },
        heavy: true,
        generates: &["protocol"],
        junit: None,
    },
    program(
        "protocol",
        Area::Protocol,
        ".",
        "bun",
        &["run", "check:protocol"],
    )
    .reads(&["protocol"]),
    // `flutter analyze`, not `dart analyze`: the panel lints need the Flutter SDK. Analysis is heavy
    // too, so no two Flutter commands resolve the same package's dependencies at once.
    program(
        "panel:analyze",
        Area::Panel,
        "panel",
        "flutter",
        &["analyze"],
    )
    .heavy()
    .reads(PANEL_SOURCES),
    program(
        "panel:testkit:analyze",
        Area::Panel,
        "panel/testkit",
        "flutter",
        &["analyze"],
    )
    .heavy()
    .reads(PANEL_SOURCES),
    program(
        "panel:widgetbook:analyze",
        Area::Panel,
        "panel/widgetbook",
        "flutter",
        &["analyze"],
    )
    .heavy()
    .reads(PANEL_SOURCES),
    program(
        "panel:app",
        Area::PanelApp,
        "panel",
        "flutter",
        &["test", PANEL_TEST_CONCURRENCY],
    )
    .heavy()
    .reads(PANEL_APP_SOURCES),
    program(
        "panel:testkit",
        Area::Panel,
        "panel/testkit",
        "flutter",
        &["test", PANEL_TEST_CONCURRENCY],
    )
    .heavy()
    .reads(PANEL_SOURCES),
    program(
        "panel:widgetbook",
        Area::Panel,
        "panel/widgetbook",
        "flutter",
        &["test", PANEL_TEST_CONCURRENCY],
    )
    .heavy()
    .reads(PANEL_SOURCES),
    Step {
        name: "gitops",
        area: Area::Gitops,
        run: Run::Native {
            describe: gitops::DESCRIBE,
            run: gitops::gitops,
        },
        heavy: false,
        // The subscription ConfigMaps it validates are tracked deployment manifests.
        generates: &[],
        junit: None,
    },
    // One native step: the install must finish before validate and build, and steps run in
    // parallel.
    Step {
        name: "docs",
        area: Area::Docs,
        run: Run::Native {
            describe: docs::DESCRIBE,
            run: docs::check,
        },
        heavy: false,
        // The site reads only its own sources.
        generates: &[],
        junit: None,
    },
    Step {
        name: "quality",
        area: Area::Quality,
        run: Run::Native {
            describe: review::DESCRIBE,
            run: review::gate,
        },
        heavy: false,
        // The rules read tracked sources only; generated output is ignored.
        generates: &[],
        junit: None,
    },
    // Building the harness already needs its own generated types, so these never wait for
    // generate.
    program(
        "xtask:lint",
        Area::Xtask,
        ".",
        "cargo",
        &[
            "clippy",
            "--locked",
            "--manifest-path",
            "xtask/Cargo.toml",
            "--all-targets",
            "--",
            "-D",
            "warnings",
        ],
    )
    .heavy(),
    program(
        "xtask:format",
        Area::Xtask,
        ".",
        "cargo",
        &["fmt", "--check", "--manifest-path", "xtask/Cargo.toml"],
    ),
    // The harness's own tests; temp dirs, `sh` children and the database step's server only,
    // never a stack.
    program(
        "xtask:test",
        Area::Xtask,
        ".",
        "cargo",
        &["test", "--locked", "--manifest-path", "xtask/Cargo.toml"],
    )
    .heavy(),
];

/// The steps of `areas`, or every step when `areas` is empty.
pub fn select(areas: &[Area]) -> Vec<&'static Step> {
    CHECKS
        .iter()
        .filter(|step| areas.is_empty() || areas.contains(&step.area))
        .collect()
}

/// The `steps` a change to `paths` affects: those whose area checks one, by path prefix, and those
/// that read generated sources written from one ([`generate::affects`]). Markdown outside the
/// documentation site documents the code and affects no area, so a change of only such Markdown
/// selects nothing.
pub fn affected<'a>(steps: Vec<&'a Step>, paths: &[std::path::PathBuf]) -> Vec<&'a Step> {
    let paths: Vec<String> = paths
        .iter()
        .filter(|path| {
            path.starts_with(DOCS_SITE)
                || path.extension().is_none_or(|extension| extension != "md")
        })
        .map(|path| path.to_string_lossy().into_owned())
        .collect();
    steps
        .into_iter()
        .filter(|step| {
            paths.iter().any(|path| {
                EVERY_AREA
                    .iter()
                    .chain(step.area.paths())
                    .any(|prefix| path.starts_with(prefix))
                    || generate::affects(step.generates, path)
            })
        })
        .collect()
}

/// An end to end suite CI runs, each of its shards on a runner of its own
/// (`cargo xtask e2e <suite> --shard <k>/<n>`).
pub struct E2eSuite {
    suite: Suite,
    /// The path prefixes beyond [`EVERY_AREA`] whose changes it proves; `None` runs it whenever a
    /// change affects any area.
    paths: Option<&'static [&'static str]>,
    /// The caches its runner restores and saves.
    caches: &'static [&'static str],
    /// The CI job whose Gradle outputs its runner restores instead of building them itself.
    gradle_outputs_from: Option<&'static str>,
    /// The runners it splits over, each running one [`Shard`] of its cases.
    shards: NonZeroU32,
    /// The minutes each shard's CI step may run, below the job's limit so a hung suite still
    /// saves its logs.
    step_minutes: u32,
}

impl E2eSuite {
    /// Its name on the command line, `cargo xtask e2e <name>`.
    pub fn name(&self) -> &'static str {
        self.suite.name()
    }
}

/// The caches a panel runner keeps: its stack generates every source, frame vectors included,
/// restores the services check's Gradle outputs for the SDK fixtures and the Realm host, builds its
/// Rust through the compiler cache, and keeps its finished Cargo builds, which a game runner shares.
const PANEL_CACHES: &[&str] = &[
    "gradle",
    "flutter",
    "frame-vectors",
    "gradle-outputs",
    "sccache",
    "cargo-builds",
];

/// The caches a playtest runner keeps: Gradle's outputs (the patched Paper among them) and the
/// game downloads. It generates only the protocol's sources, so it needs no Flutter or frame
/// vectors, and starts no stack, so it compiles no Rust but the harness.
const PLAYTEST_CACHES: &[&str] = &["gradle", "gradle-outputs", "game"];

/// The caches a game runner keeps: a playtest runner's, the compiler cache its stack's Rust builds
/// through, and the finished Cargo builds it shares with a panel runner.
const GAME_CACHES: &[&str] = &[
    "gradle",
    "gradle-outputs",
    "game",
    "sccache",
    "cargo-builds",
];

/// The end to end suites a ready pull request runs, in the order the plan lists them. The desktop
/// panel suite proves the web suite's scenarios over another transport, so only the
/// nightly run (full.yml) runs it.
const SUITES: &[E2eSuite] = &[
    E2eSuite {
        suite: Suite::PanelWeb,
        paths: None,
        caches: PANEL_CACHES,
        gradle_outputs_from: Some("check-services"),
        // Every runner builds and starts the stack, about 14 minutes, before its scenarios run, so
        // a second runner splits only the scenarios' 9 minutes: by their measured times
        // (`panel/integration_test/scenario_times.toml`) each runner gets about 4.5 of them. A
        // third would save about a minute more, since the slowest scenario (CONN-1.E1) alone
        // takes 2.
        shards: NonZeroU32::new(2).unwrap(),
        // Each shard's step takes 11 to 13 minutes with reused builds and up to 22 on a slow runner
        // that builds the stack cold; the rest of this limit leaves room for a rerun of failures.
        step_minutes: 30,
    },
    // The game suite runs Minecraft clients against Paper inside the stack's game spec.
    E2eSuite {
        suite: Suite::Game,
        paths: None,
        caches: GAME_CACHES,
        gradle_outputs_from: None,
        shards: NonZeroU32::MIN,
        // Its step takes 9 minutes with reused builds and 16 building the stack cold.
        step_minutes: 30,
    },
    // The framework's own requirements run without the stack, so only the framework and the build
    // that starts its game reach them.
    E2eSuite {
        suite: Suite::Playtest,
        paths: Some(&[
            "services/playtest/",
            "services/build-logic/",
            "services/gradle/",
            "services/gradlew",
            "services/build.gradle.kts",
            "services/settings.gradle.kts",
            "services/gradle.properties",
            "services/libs.versions.toml",
        ]),
        caches: PLAYTEST_CACHES,
        gradle_outputs_from: None,
        shards: NonZeroU32::MIN,
        // Its step takes 2 to 5 minutes; it starts no stack.
        step_minutes: 15,
    },
];

/// The end to end suites a change to `paths` affects, in [`SUITES`] order: every suite without
/// paths of its own once any area is affected, and every other one whose paths, or [`EVERY_AREA`],
/// the change touches.
pub fn affected_suites(paths: &[std::path::PathBuf]) -> Vec<&'static E2eSuite> {
    let any_area = !affected(select(&[]), paths).is_empty();
    SUITES
        .iter()
        .filter(|suite| match suite.paths {
            None => any_area,
            Some(own) => paths.iter().any(|path| {
                EVERY_AREA
                    .iter()
                    .chain(own.iter())
                    .any(|prefix| path.starts_with(prefix))
            }),
        })
        .collect()
}

/// Every end to end suite, in [`SUITES`] order.
pub fn suites() -> Vec<&'static E2eSuite> {
    SUITES.iter().collect()
}

/// `suites` as the CI matrix of the end to end jobs reads them: one job per shard of each suite,
/// with the name its job and logs carry (the suite's own when it runs whole), its suite and
/// shard, the caches it keeps, the job whose Gradle outputs it restores, if any, and the minutes
/// its step may run. The shards of a suite share its caches, since they build the same.
fn suites_json(suites: &[&E2eSuite]) -> serde_json::Value {
    suites
        .iter()
        .flat_map(|suite| Shard::split(suite.shards).map(move |shard| (suite, shard)))
        .map(|(suite, shard)| {
            let name = if shard.is_whole() {
                suite.name().to_owned()
            } else {
                format!("{}-{}-of-{}", suite.name(), shard.index(), shard.count())
            };
            serde_json::json!({
                "name": name,
                "suite": suite.name(),
                "shard": shard.to_string(),
                "caches": suite.caches.join(" "),
                "gradle-outputs-from": suite.gradle_outputs_from,
                "timeout": suite.step_minutes,
            })
        })
        .collect()
}

/// Prints `suites` as JSON (the CI matrix of the end to end jobs).
pub fn list_suites(suites: &[&E2eSuite]) {
    println!("{}", suites_json(suites));
}

/// `steps` as the CI matrix of the check jobs reads them: each job with its areas, in the order the
/// steps list them, leaving out the areas only the nightly run proves, its caches, `seeds` on a
/// job that seeds the stacks' finished builds ([`Job::seeds`]), and the job kind whose Gradle
/// build cache it reads, if any.
fn jobs_json(steps: &[&Step]) -> serde_json::Value {
    let mut jobs: Vec<(&Job, Vec<Area>)> = Vec::new();
    for area in steps.iter().map(|step| step.area) {
        let Some(job) = area.job() else { continue };
        match jobs.iter_mut().find(|(it, _)| it.name == job.name) {
            Some((_, areas)) if areas.contains(&area) => {}
            Some((_, areas)) => areas.push(area),
            None => jobs.push((job, vec![area])),
        }
    }
    jobs.into_iter()
        .map(|(job, areas)| {
            let areas: Vec<_> = areas.into_iter().map(Area::name).collect();
            let mut row = serde_json::json!({
                "job": job.name,
                "areas": areas,
                "caches": job.caches.join(" "),
            });
            // Only where true, so a workflow reads its absence as false.
            if job.seeds {
                row["seeds"] = serde_json::json!(true);
            }
            if let Some(kind) = job.gradle_outputs_from {
                row["gradle-outputs-from"] = serde_json::json!(kind);
            }
            row
        })
        .collect()
}

/// The generators whose output `steps` read, each once, in the order the steps name them.
fn generators(steps: &[&Step]) -> Vec<&'static str> {
    let mut generators = Vec::new();
    for generator in steps.iter().flat_map(|step| step.generates) {
        if !generators.contains(generator) {
            generators.push(*generator);
        }
    }
    generators
}

/// The step generating what `steps` read, or `None` when they read no generated source.
fn generate_for(steps: &[&Step]) -> Option<Step> {
    let generators = generators(steps);
    (!generators.is_empty()).then(|| generate_step(generators))
}

/// Prints the CI jobs of `steps` as JSON (the CI matrix of the check jobs).
pub fn list(steps: &[&Step]) {
    println!("{}", jobs_json(steps));
}

/// Prints the command each step runs, one per line.
pub fn print(ctx: &Context, steps: &[&Step]) {
    let generate = generate_for(steps);
    for step in generate.iter().chain(steps.iter().copied()) {
        match &step.run {
            Run::Program { cwd, program, args } => {
                let command = display(&ctx.tool(cwd, program, args));
                match *cwd {
                    "." => println!("{}: {command}", step.name),
                    cwd => println!("{}: cd {cwd} && {command}", step.name),
                }
            }
            Run::Native { describe, .. } => println!("{}: {describe}", step.name),
            Run::Generate(generators) => println!(
                "{}: {}; only {} and the generators they build on",
                step.name,
                generate::DESCRIBE,
                generators.join(", ")
            ),
        }
    }
}

/// Runs `steps`, printing one line per finished step and a short summary for each failure. An
/// interrupt stops every running step and every step still waiting for the heavy lock.
pub fn run(ctx: &Context, steps: &[&'static Step]) -> Result<()> {
    process::install_interrupt_handler();
    let logs = ctx.root.join(".xtask/logs");
    fs::create_dir_all(&logs).with_context(|| format!("cannot create {}", logs.display()))?;
    let commit = ctx
        .tool(".", "git", &["rev-parse", "HEAD"])
        .output_text()?
        .trim()
        .to_owned();
    let run = |step: &Step| run_step(ctx, step, &logs, &commit);
    let generators = generators(steps);
    if !generators.is_empty()
        && !generate::is_up_to_date(ctx, &generators)?
        && !run(&generate_step(generators))
    {
        bail!("generate failed, so no step ran");
    }
    let failed = thread::scope(|scope| {
        let (heavy, light): (Vec<&Step>, Vec<&Step>) = steps.iter().partition(|step| step.heavy);
        // The heavy steps never run together, so one thread runs them all and the run stands in
        // the machine's line once.
        let running = light
            .into_iter()
            .map(|step| vec![step])
            .chain([heavy])
            .map(|steps| {
                let names: Vec<_> = steps.iter().map(|step| step.name).collect();
                let failed = scope.spawn(|| {
                    steps
                        .into_iter()
                        .filter(|step| !run(step))
                        .map(|step| step.name)
                        .collect::<Vec<_>>()
                });
                (names, failed)
            })
            .collect::<Vec<_>>();
        running
            .into_iter()
            .flat_map(|(names, failed)| {
                failed.join().unwrap_or_else(|_| {
                    eprintln!("{}: FAILED: the harness panicked", names.join(", "));
                    names
                })
            })
            .collect::<Vec<_>>()
    });
    if !failed.is_empty() {
        bail!(
            "{} of {} steps failed: {}",
            failed.len(),
            steps.len(),
            failed.join(", ")
        );
    }
    Ok(())
}

/// Runs one step, records its `TestRun` and reports it; returns whether it passed.
fn run_step(ctx: &Context, step: &Step, logs: &Path, commit: &str) -> bool {
    let name = step.name.replace(':', "-");
    let log = logs.join(format!("{name}.log"));
    let lock = step
        .heavy
        .then(|| HeavyLock::acquire(step.name))
        .transpose();
    let queued = match &lock {
        Ok(Some(lock)) => lock.queued(),
        _ => Duration::ZERO,
    };
    let started_at = SystemTime::now();
    let started = Instant::now();
    let outcome = lock.and_then(|mut lock| {
        let outcome = execute(ctx, step, &log);
        if let Some(lock) = &mut lock {
            lock.record_outcome(outcome.is_ok());
            let log = fs::read_to_string(&log).ok();
            lock.record_gradle(log.and_then(|log| GradleTasks::of(&log)));
        }
        outcome
    });
    let elapsed = started.elapsed();
    let run = TestRun {
        runner: Runner::Step,
        commit: commit.to_owned(),
        started_at_millis: millis(started_at),
        // A step runs once; a failed step is never run again.
        attempt_policy: AttemptPolicy::Exactly(1),
        cases: vec![TestCase {
            id: step.name.to_owned(),
            attempts: vec![Attempt {
                outcome: match &outcome {
                    Ok(()) => Outcome::Passed,
                    Err(error) => Outcome::Failed(Box::new(Failure {
                        message: format!("{error:#}"),
                        ..Failure::default()
                    })),
                },
                duration_millis: i64::try_from(elapsed.as_millis()).unwrap_or(i64::MAX),
                ..Attempt::default()
            }],
            ..TestCase::default()
        }],
        logs: String::new(),
        end: RunEnd::Completed,
        ..TestRun::default()
    };
    let path = ctx.root.join(format!(".xtask/results/steps/{name}.json"));
    let written = results::write(&run, &path);
    // The tests' run is written whatever the step's outcome: a failed step is when it names
    // the tests that failed.
    let tests = step.junit.map_or(Ok(()), |root| {
        let tests = junit::run(&ctx.root.join(root), started_at, commit, millis(started_at))?;
        results::write(
            &tests,
            &ctx.root
                .join(format!(".xtask/results/steps/{name}-tests.json")),
        )
    });
    let outcome = outcome.and(written).and(tests);
    report(step, outcome, queued, elapsed, &log)
}

/// Runs the step as a process in its own group and stops the whole group when the step exits or
/// the harness is interrupted.
fn execute(ctx: &Context, step: &Step, log: &Path) -> Result<()> {
    let mut file = File::create(log).with_context(|| format!("cannot create {}", log.display()))?;
    let mut command = match &step.run {
        Run::Program { cwd, program, args } => {
            let command = ctx.tool(cwd, program, args);
            writeln!(file, "$ cd {cwd} && {}", display(&command))?;
            command
        }
        Run::Native { .. } => {
            let mut command = Command::new(std::env::current_exe()?);
            command.args(["step", step.name]).current_dir(&ctx.root);
            command
        }
        Run::Generate(generators) => {
            let mut command = Command::new(std::env::current_exe()?);
            command
                .args(["step", step.name])
                .args(generators)
                .current_dir(&ctx.root);
            command
        }
    };
    command
        .stdin(Stdio::null())
        .stdout(file.try_clone()?)
        .stderr(file);
    let mut group = Group::spawn(&mut command)
        .with_context(|| format!("{} did not start; is the devenv shell active?", step.name))?;
    let status = group.wait(None)?;
    if !status.success() {
        bail!("exited with {status}");
    }
    Ok(())
}

/// Runs the native step `name` in this process, writing to the log the graph opened as standard
/// output; `generators` names what the generate step generates. `xtask step <name>` calls this.
pub fn run_native(ctx: &Context, name: &str, generators: &[String]) -> Result<()> {
    let log = File::from(std::io::stdout().as_fd().try_clone_to_owned()?);
    if name == GENERATE {
        let generators: Vec<&str> = generators.iter().map(String::as_str).collect();
        return generate::step(ctx, Some(&log), &generators);
    }
    let Some(Run::Native { run, .. }) = CHECKS
        .iter()
        .find(|step| step.name == name)
        .map(|step| &step.run)
    else {
        bail!("{name} is not a native step");
    };
    run(ctx, &log)
}

fn report(
    step: &Step,
    outcome: Result<()>,
    queued: Duration,
    elapsed: Duration,
    log: &Path,
) -> bool {
    let seconds = elapsed.as_secs_f32();
    match outcome {
        Ok(()) => {
            // Its own time first, so a wait for another build never reads as a slow step.
            let queued = if queued < Duration::from_secs(1) {
                String::new()
            } else {
                format!(" after waiting {:.1} s", queued.as_secs_f32())
            };
            println!("{:<26} ok     {seconds:>6.1} s{queued}", step.name);
            true
        }
        Err(error) => {
            let mut summary = format!("{:<26} FAILED after {seconds:.1} s: {error:#}\n", step.name);
            for line in process::log_tail(log, FAILURE_TAIL) {
                summary.push_str(&format!("  {line}\n"));
            }
            summary.push_str(&format!("  full log: {}", log.display()));
            eprintln!("{summary}");
            false
        }
    }
}

fn millis(time: SystemTime) -> i64 {
    time.duration_since(UNIX_EPOCH).map_or(0, |since| {
        i64::try_from(since.as_millis()).unwrap_or(i64::MAX)
    })
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeSet;
    use std::path::PathBuf;

    use super::*;
    use crate::test_support::{TempRoot, area_names, failure_message, shell};

    #[test]
    fn the_framework_suite_runs_only_when_the_framework_or_what_every_area_reads_changed() {
        let suites = |paths: &[&str]| {
            affected_suites(&paths.iter().map(PathBuf::from).collect::<Vec<_>>())
                .into_iter()
                .map(E2eSuite::name)
                .collect::<Vec<_>>()
        };

        assert_eq!(
            suites(&["services/runtime/engine/core/src/main/kotlin/Engine.kt"]),
            ["panel-web", "game"]
        );
        assert_eq!(
            suites(&["services/playtest/plugin/src/main/java/Attempts.java"]),
            ["panel-web", "game", "playtest"]
        );
        assert_eq!(
            suites(&["services/build-logic/src/main/kotlin/game-test.gradle.kts"]),
            ["panel-web", "game", "playtest"]
        );
        assert_eq!(
            suites(&["xtask/src/main.rs"]),
            ["panel-web", "game", "playtest"]
        );
        assert_eq!(suites(&["panel/lib/main.dart"]), ["panel-web", "game"]);
        assert!(suites(&["docs/design/game-verification/README.md"]).is_empty());
    }

    /// The desktop panel suite proves the same scenarios as the web one over another transport, so
    /// the nightly run proves it and no pull request waits for it.
    #[test]
    fn the_desktop_panel_suite_runs_nightly_and_never_in_a_pull_request() {
        let everything = [
            "xtask/src/main.rs",
            "panel/lib/main.dart",
            "services/playtest/plugin/src/main/java/Attempts.java",
        ]
        .map(PathBuf::from);
        assert!(
            affected_suites(&everything)
                .iter()
                .all(|suite| suite.name() != "panel")
        );
    }

    /// Each shard runs on a runner of its own, so its job and its uploaded logs carry its name.
    #[test]
    fn the_ci_plan_lists_each_shard_of_each_suite_with_its_caches_outputs_and_step_limit() {
        let job = |name: &str,
                   suite: &str,
                   shard: &str,
                   caches: &str,
                   gradle_outputs_from: Option<&str>,
                   timeout: u32| {
            serde_json::json!({
                "name": name,
                "suite": suite,
                "shard": shard,
                "caches": caches,
                "gradle-outputs-from": gradle_outputs_from,
                "timeout": timeout,
            })
        };
        let panel = "gradle flutter frame-vectors gradle-outputs sccache cargo-builds";
        // The suites that start the stack build its Rust through the compiler cache and keep
        // its finished builds; the framework's own suite compiles none.
        assert_eq!(
            suites_json(&affected_suites(&[PathBuf::from("xtask/src/main.rs")])),
            serde_json::json!([
                job(
                    "panel-web-1-of-2",
                    "panel-web",
                    "1/2",
                    panel,
                    Some("check-services"),
                    30
                ),
                job(
                    "panel-web-2-of-2",
                    "panel-web",
                    "2/2",
                    panel,
                    Some("check-services"),
                    30
                ),
                job(
                    "game",
                    "game",
                    "1/1",
                    "gradle gradle-outputs game sccache cargo-builds",
                    None,
                    30
                ),
                job(
                    "playtest",
                    "playtest",
                    "1/1",
                    "gradle gradle-outputs game",
                    None,
                    15
                ),
            ])
        );
    }

    /// CI passes each planned job's suite and shard to `cargo xtask e2e`.
    #[test]
    fn every_planned_shard_is_one_its_suite_runs() {
        for job in suites_json(&suites()).as_array().unwrap() {
            let (suite, shard) = (
                job["suite"].as_str().unwrap(),
                job["shard"].as_str().unwrap(),
            );
            let args = crate::test_support::e2e_args(&[suite, "--shard", shard]).unwrap();
            assert!(args.shard().is_ok(), "{suite} {shard}");
        }
    }

    /// Every CI job sets up its own shell and caches first, so the areas that take seconds share
    /// one job and each area that compiles a stack of its own gets a job.
    #[test]
    fn the_ci_plan_runs_the_light_areas_in_one_fast_job_and_each_heavy_area_in_its_own() {
        let everything = affected(select(&[]), &[PathBuf::from("xtask/src/graph.rs")]);
        assert_eq!(
            jobs_json(&everything),
            serde_json::json!([
                {
                    "job": "services",
                    "areas": ["services"],
                    "caches": "gradle gradle-outputs flutter frame-vectors",
                },
                {"job": "backend", "areas": ["backend"], "caches": "frame-vectors sccache"},
                // The end to end suites never run on a push, so a push's components job, which
                // builds the components the stacks start from anyway, seeds the rest; no other
                // job does.
                {
                    "job": "components",
                    "areas": ["components"],
                    "caches": "sccache",
                    "seeds": true,
                },
                {
                    "job": "fast",
                    "areas": ["protocol", "gitops", "docs", "quality", "xtask"],
                    "caches": "",
                },
                {
                    "job": "panel",
                    "areas": ["panel"],
                    "caches": "gradle flutter gradle-outputs",
                    "gradle-outputs-from": "check-services",
                },
                // The app's tests take as long as the rest of the panel's steps together, so
                // they run beside them.
                {
                    "job": "panel-app",
                    "areas": ["panel-app"],
                    "caches": "gradle flutter frame-vectors gradle-outputs",
                    "gradle-outputs-from": "check-services",
                },
            ])
        );
    }

    /// A job generates only what its steps read, so a backend or harness job never waits for
    /// Flutter or Gradle to write the panel's and the SDK's sources.
    #[test]
    fn each_check_generates_only_the_sources_its_steps_read() {
        let generators_of = |areas: &[Area]| generators(&select(areas));
        assert_eq!(
            generators_of(&[Area::Backend]),
            ["protocol", "frame-vectors"]
        );
        assert_eq!(generators_of(&[Area::Components]), ["protocol"]);
        assert_eq!(
            generators_of(&[Area::Protocol, Area::Gitops, Area::Docs, Area::Quality]),
            ["protocol"]
        );
        assert!(generators_of(&[Area::Xtask, Area::Gitops, Area::Docs, Area::Quality]).is_empty());
        // Only the app's tests read the frame vectors.
        assert_eq!(generators_of(&[Area::Panel]), ["panel/widgetbook"]);
        // The app's tests compile against the testkit, not the widgetbook or the creation
        // fixtures.
        assert_eq!(
            generators_of(&[Area::PanelApp]),
            ["panel/testkit", "frame-vectors"]
        );
        assert_eq!(
            generators_of(&[Area::Services, Area::Backend]),
            [
                "protocol",
                "sdk-fixtures",
                "creation-fixtures",
                "frame-vectors"
            ]
        );
    }

    /// A job restores the Gradle build cache of the job kind its runner calls `check-<job>`
    /// (ci.yml); a name that matches no kind falls back to any kind's entry without failing.
    #[test]
    fn the_panel_jobs_read_the_gradle_outputs_of_the_services_check() {
        let services = format!("check-{}", Area::Services.job().unwrap().name);
        for area in [Area::Panel, Area::PanelApp] {
            assert_eq!(
                area.job().unwrap().gradle_outputs_from,
                Some(services.as_str())
            );
        }
        assert_eq!(
            SUITES[0].gradle_outputs_from,
            Some(services.as_str()),
            "the panel web suite"
        );
    }

    /// The areas of the CI jobs a change to `path` runs, in the order the plan lists them.
    fn planned_areas(path: &str) -> Vec<String> {
        jobs_json(&affected(select(&[]), &[PathBuf::from(path)]))
            .as_array()
            .unwrap()
            .iter()
            .flat_map(|job| job["areas"].as_array().unwrap())
            .map(|area| area.as_str().unwrap().to_owned())
            .collect()
    }

    /// The panel's tests feed nothing outside the panel, unlike its sources.
    #[test]
    fn a_change_lists_only_the_jobs_of_the_areas_it_affects() {
        let panel = affected(select(&[]), &[PathBuf::from("panel/test/a_test.dart")]);
        assert_eq!(
            jobs_json(&panel),
            serde_json::json!([
                {
                    "job": "panel",
                    "areas": ["panel"],
                    "caches": "gradle flutter gradle-outputs",
                    "gradle-outputs-from": "check-services",
                },
                {
                    "job": "panel-app",
                    "areas": ["panel-app"],
                    "caches": "gradle flutter frame-vectors gradle-outputs",
                    "gradle-outputs-from": "check-services",
                },
                {"job": "fast", "areas": ["quality"], "caches": ""},
            ])
        );
    }

    /// A fixture one language writes and another reads carries a change across, so both sides run.
    #[test]
    fn a_change_to_what_a_generated_fixture_is_written_from_runs_the_areas_that_read_it() {
        // The Realm commits the creation edit the panel wrote.
        for path in [
            "panel/lib/a.dart",
            "panel/testkit/lib/a.dart",
            "panel/testkit/tool/write_creation_fixtures.dart",
        ] {
            assert_eq!(
                planned_areas(path),
                ["services", "panel", "panel-app", "quality"],
                "{path}"
            );
        }
        // The panel embeds the catalog the SDK compiled and evaluates its expression corpus.
        for path in [
            "services/sdk/typewriter-api/src/main/kotlin/A.kt",
            "services/sdk/typewriter-contracts/src/main/kotlin/A.kt",
            "services/sdk/typewriter-codegen/src/main/kotlin/A.kt",
        ] {
            assert_eq!(
                planned_areas(path),
                ["services", "panel", "panel-app", "quality"],
                "{path}"
            );
        }
        // Every transport assembles the frames the backend framer planned.
        assert_eq!(
            planned_areas("backend/wasmcloud-utils/src/transport/frame.rs"),
            [
                "services",
                "backend",
                "components",
                "panel-app",
                "gitops",
                "quality"
            ]
        );
    }

    #[test]
    fn a_change_no_generated_fixture_is_written_from_stays_in_its_own_areas() {
        let backend = ["backend", "components", "gitops", "quality"];
        assert_eq!(
            planned_areas("backend/wasmcloud-utils/src/database/mod.rs"),
            backend
        );
        assert_eq!(
            planned_areas("backend/service/service-identity/deploy/base/workloaddeployment.yaml"),
            backend
        );
        assert_eq!(
            planned_areas("services/runtime/realm/src/main/kotlin/A.kt"),
            ["services", "quality"]
        );
    }

    /// The realm's scale gates take minutes on their own; the nightly run measures them on every
    /// realm, so no pull request lists them.
    #[test]
    fn a_realm_change_leaves_the_realm_scale_gates_to_the_nightly_run() {
        let realm = affected(
            select(&[]),
            &[PathBuf::from("services/runtime/realm/src/main/kotlin/A.kt")],
        );
        assert!(jobs_json(&realm).as_array().unwrap().iter().all(|job| {
            job["areas"]
                .as_array()
                .unwrap()
                .iter()
                .all(|area| area != "realm-scale")
        }));
        assert_eq!(
            select(&[Area::RealmScale])
                .iter()
                .map(|step| step.name)
                .collect::<Vec<_>>(),
            ["realm-scale"]
        );
    }

    #[test]
    fn a_documentation_change_runs_nothing() {
        assert!(
            area_names(&affected(
                select(&[]),
                &[PathBuf::from("README.md"), PathBuf::from("panel/AGENTS.md")]
            ))
            .is_empty()
        );
    }

    #[test]
    fn markdown_of_the_documentation_site_runs_the_docs() {
        assert_eq!(
            area_names(&affected(
                select(&[]),
                &[PathBuf::from("documentation/src/content/docs/index.md")]
            )),
            BTreeSet::from(["docs"].map(String::from))
        );
    }

    #[test]
    fn a_quarantine_change_runs_every_area() {
        assert_eq!(
            area_names(&affected(
                select(&[]),
                &[PathBuf::from("harness/quarantine.toml")]
            )),
            area_names(&select(&[]))
        );
    }

    #[test]
    fn a_harness_change_runs_every_area() {
        assert_eq!(
            area_names(&affected(
                select(&[]),
                &[PathBuf::from("xtask/src/graph.rs")]
            )),
            area_names(&select(&[]))
        );
    }

    #[test]
    fn a_commit_scope_change_runs_the_harness_checks() {
        assert_eq!(
            area_names(&affected(
                select(&[]),
                &[PathBuf::from("commit-scopes.json")]
            )),
            BTreeSet::from(["xtask"].map(String::from))
        );
    }

    #[test]
    fn a_failing_step_fails_and_records_its_failure() {
        let root = TempRoot::new();
        let passed = run_step(
            &root.ctx,
            &shell("test:fails", "exit 3"),
            &root.dir("logs"),
            "commit",
        );
        let run = results::read(&root.path(".xtask/results/steps/test-fails.json")).unwrap();
        assert!(!passed);
        assert_eq!(run.cases[0].id, "test:fails");
        assert!(failure_message(&run.cases[0].attempts[0].outcome).contains("exit status: 3"));
    }

    #[test]
    fn a_passing_step_records_its_pass() {
        let root = TempRoot::new();
        let passed = run_step(
            &root.ctx,
            &shell("test:passes", "true"),
            &root.dir("logs"),
            "commit",
        );
        let run = results::read(&root.path(".xtask/results/steps/test-passes.json")).unwrap();
        assert!(passed);
        assert_eq!(run.cases[0].attempts[0].outcome, Outcome::Passed);
    }
}
