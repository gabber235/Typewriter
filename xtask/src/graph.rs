//! The pull request gate as data. Each step is one program invocation (or one native function),
//! so `--print` can show the plain command and anyone can run it by hand.
//!
//! A `generate` step runs first whenever a selected step reads generated sources and one of the
//! generators they need is stale; the light steps then run in parallel, and beside them the heavy
//! steps one after another, each under the machine wide [`HeavyLock`]. Every step runs as a
//! process in its own group, native steps as `xtask step <name>`, so an interrupt stops everything
//! the step started. Every step writes its output to `.xtask/logs/<step>.log` and its `TestRun` to
//! `.xtask/results/steps/<step>.json`. A step has no time budget of its own: a slow machine is no
//! failure, and CI gives each job one timeout. A result is kept with a fingerprint of the files the
//! step read ([`crate::proof`]), so the same files are not checked twice on one machine, and a step
//! whose files changed while it ran proves nothing and fails. On failure the terminal shows only the step, why it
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
use crate::lock::{HeavyLock, study};
use crate::process::{self, Group};
use crate::proof::{self, Inputs, Proof, Proofs};
use crate::results::{self, Attempt, AttemptPolicy, Failure, Outcome, RunEnd, TestCase, TestRun};
use crate::skirout::base::harness::v1::test_run::Runner;
use crate::{
    CommandExt as _, Context, components, database, display, docs, generate, gitops, panel, report,
    review, services, tooling,
};

/// How many trailing log lines a failure prints.
pub const FAILURE_TAIL: usize = 20;

/// How many logs of earlier runs of a step a worktree keeps beside the last one.
const KEPT_LOGS: usize = 8;

/// What a check does with results this machine already has.
#[derive(Clone, Copy, Default)]
pub struct Reuse {
    /// Runs a step again although it passed with the same files.
    pub rerun: bool,
    /// Prints each result for another machine to read ([`Proof::received`]).
    pub emit: bool,
}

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
    pub fn name(self) -> &'static str {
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
                caches: &[
                    "gradle",
                    "gradle-outputs",
                    "flutter",
                    "frame-vectors",
                    "panel-builders",
                ],
                seeds: true,
            }),
            // The two Rust jobs each fill a compiler cache of their own; the end to end stacks read
            // the components job's, which compiles what they build.
            Self::Backend => Some(&Job {
                name: "backend",
                caches: &["frame-vectors", "sccache"],
                seeds: true,
            }),
            // It builds the components the stacks start from anyway, so a seeding run also builds the
            // stack binary here and keeps both.
            Self::Components => Some(&Job {
                name: "components",
                caches: &["sccache"],
                seeds: true,
            }),
            // Gradle writes the SDK fixtures the panel embeds; the services check builds the same
            // SDK, so its build cache saves the panel jobs that Gradle build (as the panel suites).
            Self::Panel => Some(&PANEL_JOB),
            // A runner of its own, so the app's tests run beside the rest of the panel's steps.
            Self::PanelApp => Some(&Job {
                name: "panel-app",
                caches: &[
                    "gradle",
                    "flutter",
                    "frame-vectors",
                    "gradle-outputs",
                    "panel-builders",
                ],
                ..PANEL_JOB
            }),
            Self::Protocol | Self::Gitops | Self::Docs | Self::Quality | Self::Xtask => {
                Some(&Job {
                    name: "fast",
                    caches: &[],
                    seeds: false,
                })
            }
            Self::RealmScale => None,
        }
    }

    /// The path prefixes whose changes this area checks, beyond [`EVERY_AREA`].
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

impl Area {
    /// The path prefixes its steps read beyond [`Area::paths`], although a change there does not
    /// select the area.
    fn also_reads(self) -> &'static [&'static str] {
        match self {
            Self::RealmScale => &["services/"],
            // The harness's tests compare its lists with the build scripts, packages and measured
            // times of the other areas, and it compiles in what the secrets are.
            Self::Xtask => &["services/", "backend/", "panel/", "secretspec.toml"],
            _ => &[],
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
    caches: &["gradle", "flutter", "gradle-outputs", "panel-builders"],
    seeds: false,
};

/// One CI job of the check graph: a runner of its own for one or more areas.
struct Job {
    name: &'static str,
    /// The tool caches its runner restores (`caches` in .github/actions/devenv).
    caches: &'static [&'static str],
    /// Whether it saves those caches in a seeding run (`seeds-caches` in .github/actions/devenv).
    seeds: bool,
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
pub const PANEL_TEST_CONCURRENCY: &str = "--concurrency=4";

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
    /// The step that must pass before this one is worth its time: tests of code that does not
    /// compile fail one file at a time. It comes earlier in [`CHECKS`] and is as heavy.
    pub after: Option<&'static str>,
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
        after: None,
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

    const fn after(mut self, step: &'static str) -> Self {
        self.after = Some(step);
        self
    }

    const fn reads(mut self, generates: &'static [&'static str]) -> Self {
        self.generates = generates;
        self
    }

    /// Whether what the step finds can depend on the file `path`: the files whose changes select its
    /// area, and those its area only reads.
    pub fn reads_file(&self, path: &str) -> bool {
        // The project rules scan every source, Markdown too.
        self.area == Area::Quality
            || (!documents(path)
                && EVERY_AREA
                    .iter()
                    .chain(self.area.paths())
                    .chain(self.area.also_reads())
                    .any(|prefix| path.starts_with(prefix)))
    }

    /// Whether it judges the change since the base commit rather than the files alone.
    pub fn compares_with_base(&self) -> bool {
        self.area == Area::Quality
    }
}

/// Whether `path` is Markdown that documents the code, which no area but the project rules reads.
fn documents(path: &str) -> bool {
    path.ends_with(".md") && !path.starts_with(DOCS_SITE)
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
        after: None,
    }
}

/// The name of the step that generates sources, `xtask step generate <generator>...`.
const GENERATE: &str = "generate";

pub const CHECKS: &[Step] = &[
    // The root `check` includes the imprint build.
    Step {
        name: "services",
        area: Area::Services,
        run: Run::Native {
            describe: services::DESCRIBE,
            run: services::check,
        },
        heavy: true,
        generates: SERVICES_SOURCES,
        junit: Some("services"),
        after: None,
    },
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
        after: None,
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
        after: None,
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
    Step {
        name: "panel:analyze",
        area: Area::Panel,
        run: Run::Native {
            describe: panel::DESCRIBE,
            run: panel::analyze,
        },
        heavy: true,
        generates: PANEL_SOURCES,
        junit: None,
        after: None,
    },
    program(
        "panel:app",
        Area::PanelApp,
        "panel",
        "flutter",
        &["test", PANEL_TEST_CONCURRENCY],
    )
    .heavy()
    .reads(PANEL_APP_SOURCES)
    .after("panel:analyze"),
    program(
        "panel:testkit",
        Area::Panel,
        "panel/testkit",
        "flutter",
        &["test", PANEL_TEST_CONCURRENCY],
    )
    .heavy()
    .reads(PANEL_SOURCES)
    .after("panel:analyze"),
    program(
        "panel:widgetbook",
        Area::Panel,
        "panel/widgetbook",
        "flutter",
        &["test", PANEL_TEST_CONCURRENCY],
    )
    .heavy()
    .reads(PANEL_SOURCES)
    .after("panel:analyze"),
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
        after: None,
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
        after: None,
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
        after: None,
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

/// The `steps` whose area a change to `paths` affects, by path prefix. Markdown outside the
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
    /// The caches its runner restores.
    caches: &'static [&'static str],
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

    /// The parts it splits into, each on a runner of its own.
    fn parts(&self) -> impl Iterator<Item = Shard> {
        Shard::split(self.shards)
    }
}

/// The caches a panel runner restores: its stack generates every source, frame vectors included,
/// takes the SDK fixtures and the Realm host from Gradle's outputs, builds its Rust through the
/// compiler cache, and reuses the finished Cargo builds.
const PANEL_CACHES: &[&str] = &[
    "gradle",
    "flutter",
    "frame-vectors",
    "gradle-outputs",
    "sccache",
    "cargo-builds",
    "panel-builders",
];

/// The caches a playtest runner restores: it generates only the protocol's sources, so it needs no
/// Flutter or frame vectors, and starts no stack, so it compiles no Rust but the harness. It
/// downloads the game each run: a cache of that took 660 MB and saved no measurable time.
const PLAYTEST_CACHES: &[&str] = &["gradle", "gradle-outputs"];

/// The caches a game runner restores: a playtest runner's, the compiler cache its stack's Rust
/// builds through, and the finished Cargo builds.
const GAME_CACHES: &[&str] = &["gradle", "gradle-outputs", "sccache", "cargo-builds"];

/// The end to end suites a ready pull request runs, in the order the plan lists them. The desktop
/// panel suite proves the web suite's scenarios over another transport, so only the
/// nightly run (full.yml) runs it.
const SUITES: &[E2eSuite] = &[
    E2eSuite {
        suite: Suite::PanelWeb,
        paths: None,
        caches: PANEL_CACHES,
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

/// The parts CI runs `suite` in, for `cargo xtask e2e <suite> --as-ci`; `None` for a suite no pull
/// request runs.
pub fn ci_shards(suite: Suite) -> Option<Vec<Shard>> {
    let planned = SUITES.iter().find(|planned| planned.suite == suite)?;
    Some(planned.parts().collect())
}

/// Every end to end suite, in [`SUITES`] order.
pub fn suites() -> Vec<&'static E2eSuite> {
    SUITES.iter().collect()
}

/// `suites` as the CI matrix of the end to end jobs reads them: one job per shard of each suite,
/// with the name its job and logs carry (the suite's own when it runs whole), its suite and
/// shard, the caches it restores and the minutes its step may run. The shards of a suite share its caches, since they build the same.
fn suites_json(suites: &[&E2eSuite]) -> serde_json::Value {
    suites
        .iter()
        .flat_map(|suite| suite.parts().map(move |shard| (suite, shard)))
        .map(|(suite, shard)| {
            serde_json::json!({
                "name": shard.name(suite.name()),
                "suite": suite.name(),
                "shard": shard.to_string(),
                "caches": suite.caches.join(" "),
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
/// steps list them, leaving out the areas only the nightly run proves, its caches, and `seeds` on a
/// job that saves them in a seeding run ([`Job::seeds`]).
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

pub fn sources(areas: &[Area]) -> Vec<&'static str> {
    if areas.is_empty() {
        generate::ALL.to_vec()
    } else {
        generators(&select(areas))
    }
}

/// Prepares the same sources as the selected checks, or all sources when no area is given.
pub fn generate(ctx: &Context, areas: &[Area]) -> Result<()> {
    let sources = sources(areas);
    if sources.is_empty() {
        let areas: Vec<_> = areas.iter().map(|area| area.name()).collect();
        eprintln!(
            "nothing to generate: {} read no generated sources",
            areas.join(", ")
        );
        return Ok(());
    }
    tooling::warn(ctx);
    generate::generate(ctx, &sources)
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

/// A narrower inner loop for uncommitted edits. The requested graph never changes.
fn focus(steps: &[&Step], paths: &[std::path::PathBuf]) -> Option<String> {
    if paths.is_empty() {
        return None;
    }
    // The harness affects every area at submission. Its own tests are the
    // smallest first check while iterating on a harness-only change.
    let relevant = if paths.iter().any(|path| path.starts_with("xtask/src"))
        && paths.iter().all(|path| {
            path.starts_with("xtask/src")
                || (!path.starts_with(DOCS_SITE) && path.extension().is_some_and(|ext| ext == "md"))
        }) {
        select(&[Area::Xtask])
    } else {
        affected(select(&[]), paths)
    };
    let mut names = Vec::new();
    for step in relevant {
        if step.area != Area::Quality && !names.contains(&step.area.name()) {
            names.push(step.area.name());
        }
    }
    if !steps
        .iter()
        .any(|s| s.heavy && !names.contains(&s.area.name()))
        || names
            .iter()
            .any(|name| !steps.iter().any(|s| s.area.name() == *name))
    {
        return None;
    }
    names.push("quality");
    Some(format!("cargo xtask check {}", names.join(" ")))
}

pub fn advice(ctx: &Context, steps: &[&Step]) {
    if std::env::var_os("CI").is_some() || !steps.iter().any(|s| s.heavy) {
        return;
    }
    if let Ok(paths) = review::changed_paths(ctx, Some("HEAD"))
        && let Some(hint) = focus(steps, &paths)
    {
        eprintln!(
            "For a first pass on uncommitted edits, try `{hint}`. This plan is unchanged. Verify the whole diff before submission."
        );
    }
}

/// Runs `steps`, printing one line per finished step and a short summary for each failure. An
/// interrupt stops every running step and every step still waiting for the heavy lock.
pub fn run(ctx: &Context, steps: &[&'static Step], reuse: Reuse) -> Result<()> {
    process::install_interrupt_handler();
    tooling::warn(ctx);
    advice(ctx, steps);
    let started = Instant::now();
    let counters = std::sync::Mutex::new(study::Check {
        id: study::run_id().to_owned(),
        elapsed_ms: 0,
        heavy_ms: 0,
        light_ms: 0,
        passed: false,
        steps: Vec::new(),
    });
    let outcome = run_graph(ctx, steps, &counters, reuse);
    if let Ok(mut check) = counters.into_inner() {
        check.elapsed_ms = crate::lock::millis(started.elapsed());
        check.passed = outcome.is_ok();
        if let Err(error) = check.record() {
            eprintln!("Queue history unavailable: {error:#}");
        }
    }
    outcome
}

fn run_graph(
    ctx: &Context,
    steps: &[&'static Step],
    counters: &std::sync::Mutex<study::Check>,
    reuse: Reuse,
) -> Result<()> {
    let logs = ctx.root.join(".xtask/logs");
    fs::create_dir_all(&logs).with_context(|| format!("cannot create {}", logs.display()))?;
    let commit = ctx
        .tool(".", "git", &["rev-parse", "HEAD"])
        .output_text()?
        .trim()
        .to_owned();
    let proofs = Proofs::of(ctx);
    let run = |step: &Step| {
        let start = Instant::now();
        let passed = run_step(ctx, step, &logs, &commit, proofs.as_ref(), reuse);
        if let Ok(mut check) = counters.lock() {
            let elapsed = crate::lock::millis(start.elapsed());
            if step.heavy {
                check.heavy_ms += elapsed;
                check.steps.push(step.name.to_owned());
            } else {
                check.light_ms = check.light_ms.max(elapsed);
            }
        }
        passed
    };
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
                let failed = scope.spawn(|| failures_in_order(steps, &run));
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

/// Runs `steps` one after another and names those that failed. A step whose `after` step failed is
/// not run and counts as failed, since nothing is known about it.
fn failures_in_order(steps: Vec<&Step>, run: &dyn Fn(&Step) -> bool) -> Vec<&'static str> {
    let mut failed: Vec<&'static str> = Vec::new();
    for step in steps {
        match step.after.filter(|earlier| failed.contains(earlier)) {
            Some(earlier) => {
                eprintln!("{:<26} NOT RUN: {earlier} failed", step.name);
                failed.push(step.name);
            }
            None if run(step) => {}
            None => failed.push(step.name),
        }
    }
    failed
}

/// The passing result `step` already has for its files as they are now, and those files. A
/// generate step has none: its generators have stamps of their own.
fn known(
    ctx: &Context,
    step: &Step,
    proofs: Option<&Proofs>,
    reuse: Reuse,
) -> Result<Option<(Inputs, Option<Proof>)>> {
    let Some(proofs) = proofs.filter(|_| !matches!(step.run, Run::Generate(_))) else {
        return Ok(None);
    };
    let inputs = Inputs::of(ctx, step)
        .with_context(|| format!("cannot tell which files {} reads", step.name))?;
    let proof = proofs
        .find(step.name, &inputs.fingerprint())
        .filter(|proof| proof.passed && !reuse.rerun);
    Ok(Some((inputs, proof)))
}

/// Says that `step` needs no run, because it passed with the same files.
fn report_known(step: &Step, proof: &Proof, reuse: Reuse) -> bool {
    println!("{:<26} ok     already passed {}", step.name, proof.when());
    emit(proof, reuse);
    true
}

fn emit(proof: &Proof, reuse: Reuse) {
    if reuse.emit
        && let Ok(line) = proof.emitted()
    {
        println!("{line}");
    }
}

/// Runs one step, records its `TestRun` and reports it; returns whether it passed.
fn run_step(
    ctx: &Context,
    step: &Step,
    logs: &Path,
    commit: &str,
    proofs: Option<&Proofs>,
    reuse: Reuse,
) -> bool {
    let name = step.name.replace(':', "-");
    let log = logs.join(format!("{name}.log"));
    // Asked before joining the line, which can take longer than the step.
    if let Ok(Some((_, Some(proof)))) = known(ctx, step, proofs, reuse) {
        return report_known(step, &proof, reuse);
    }
    let lock = step
        .heavy
        .then(|| HeavyLock::acquire(step.name))
        .transpose();
    let queued = match &lock {
        Ok(Some(lock)) => lock.queued(),
        _ => Duration::ZERO,
    };
    // The files as they are when the step starts, not when it joined the line: an edit made while it
    // waited can need new generated sources, and another worktree may have proven the same files.
    let settled = match &lock {
        Ok(Some(_)) if !step.generates.is_empty() => generate::step(ctx, None, step.generates),
        _ => Ok(()),
    };
    let before = match settled.and_then(|()| known(ctx, step, proofs, reuse)) {
        Ok(Some((_, Some(proof)))) => {
            if let Ok(Some(mut lock)) = lock {
                lock.record_outcome(true);
            }
            return report_known(step, &proof, reuse);
        }
        Ok(before) => Ok(before.map(|(inputs, _)| inputs)),
        Err(error) => Err(error),
    };
    let started_at = SystemTime::now();
    let started = Instant::now();
    let outcome = lock.and_then(|mut lock| {
        let outcome = before
            .map(|before| (execute(ctx, step, &log), before))
            .and_then(|(outcome, before)| {
                let kept = keep_log(&log, started_at);
                let Some((proofs, before)) = proofs.zip(before) else {
                    return outcome;
                };
                let result = Finished {
                    step,
                    passed: outcome.is_ok(),
                    took: started.elapsed(),
                    log: kept,
                };
                match (outcome, record_proof(ctx, proofs, &before, result, reuse)) {
                    (Err(failed), Err(changed)) => Err(failed.context(format!("{changed:#}"))),
                    (outcome, recorded) => outcome.and(recorded),
                }
            });
        if let Some(lock) = &mut lock {
            lock.record_outcome(outcome.is_ok());
            if let Ok(text) = fs::read_to_string(&log) {
                lock.record_build(&text);
            }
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
    let passed = report(step, outcome, queued, elapsed, &log);
    if !passed {
        report::known_problems(ctx, &log);
    }
    passed
}

/// A step that ran to its end.
struct Finished<'a> {
    step: &'a Step,
    passed: bool,
    took: Duration,
    log: Option<std::path::PathBuf>,
}

/// Records what the step found about the files `before` it ran. Fails without recording when they
/// changed while it ran: it then read some files as they were and some as they are.
fn record_proof(
    ctx: &Context,
    proofs: &Proofs,
    before: &Inputs,
    finished: Finished,
    reuse: Reuse,
) -> Result<()> {
    // An interrupted step was stopped, so it found nothing.
    if process::interrupted() {
        return Ok(());
    }
    let after = Inputs::of(ctx, finished.step)?;
    let changed = after.changed_since(before);
    if let Some(first) = changed.first() {
        bail!(
            "{first}{} changed while it ran, so the result proves nothing; run it again",
            match changed.len() - 1 {
                0 => String::new(),
                more => format!(" and {more} more files"),
            }
        );
    }
    let proof = Proof {
        step: finished.step.name.to_owned(),
        fingerprint: before.fingerprint(),
        passed: finished.passed,
        finished_at_secs: proof::now_secs(),
        took_millis: crate::lock::millis(finished.took),
        ran_in: proof::worktree_name(&ctx.root),
        log: finished.log,
    };
    // Without a record the step still found what it found.
    if let Err(error) = proofs.save(&proof) {
        eprintln!("{}: its result is not kept: {error:#}", proof.step);
    }
    emit(&proof, reuse);
    Ok(())
}

/// Copies a finished run's log to where the next run does not overwrite it, and forgets the oldest.
/// None when it cannot, since the log only helps a reader.
pub fn keep_log(log: &Path, started_at: SystemTime) -> Option<std::path::PathBuf> {
    let name = log.file_stem()?.to_str()?;
    let folder = log.parent()?.join("earlier").join(name);
    fs::create_dir_all(&folder).ok()?;
    let kept = folder.join(format!("{}.log", millis(started_at)));
    fs::copy(log, &kept).ok()?;
    let mut logs: Vec<_> = fs::read_dir(&folder)
        .ok()?
        .filter_map(|entry| Some(entry.ok()?.path()))
        .collect();
    // Named after their start, in as many digits, so by name is by age.
    logs.sort();
    for old in logs.iter().rev().skip(KEPT_LOGS) {
        let _ = fs::remove_file(old);
    }
    Some(kept)
}

/// Prints what is proven about the files as they are now, for every step the change since `base`
/// affects. Fails unless all of them passed.
pub fn status(ctx: &Context, base: Option<&str>) -> Result<()> {
    let Some(proofs) = Proofs::of(ctx) else {
        bail!("no results are kept in CI; its jobs are the results");
    };
    let paths = review::changed_paths(ctx, base)?;
    let steps: Vec<&Step> = affected(select(&[]), &paths)
        .into_iter()
        .filter(|step| step.area.job().is_some() && step.area != Area::Quality)
        .chain(select(&[Area::Quality]))
        .collect();
    let read: Vec<&str> = steps
        .iter()
        .flat_map(|step| step.generates)
        .copied()
        .collect();
    let stale = generate::stale(ctx, &read)?;
    let mut open: Vec<&str> = Vec::new();
    for step in steps {
        let state = if step.generates.iter().any(|name| stale.contains(name)) {
            Err("not checked: its generated sources are stale".to_owned())
        } else {
            match proofs.find(step.name, &Inputs::against(ctx, step, base)?.fingerprint()) {
                Some(proof) if proof.passed => Ok(proof.when()),
                Some(proof) => Err(format!(
                    "FAILED {}{}",
                    proof.when(),
                    proof
                        .log
                        .map_or_else(String::new, |log| format!(": {}", log.display()))
                )),
                None => Err("not checked with these files".to_owned()),
            }
        };
        match state {
            Ok(when) => println!("{:<26} passed {when}", step.name),
            Err(why) => {
                println!("{:<26} {why}", step.name);
                if !open.contains(&step.area.name()) {
                    open.push(step.area.name());
                }
            }
        }
    }
    if !open.is_empty() {
        // The project rules compare with the base their run finds by itself, so name another one.
        let base = base.map_or_else(String::new, |base| format!("XTASK_BASE={base} "));
        bail!(
            "not proven yet; run `{base}cargo xtask check {}`",
            open.join(" ")
        );
    }
    println!("every check this change affects passed with these files");
    Ok(())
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
    fn the_ci_plan_lists_each_shard_of_each_suite_with_its_caches_and_step_limit() {
        let job = |name: &str, suite: &str, shard: &str, caches: &str, timeout: u32| {
            serde_json::json!({
                "name": name,
                "suite": suite,
                "shard": shard,
                "caches": caches,
                "timeout": timeout,
            })
        };
        let panel =
            "gradle flutter frame-vectors gradle-outputs sccache cargo-builds panel-builders";
        // The suites that start the stack build its Rust through the compiler cache and reuse
        // its finished builds; the framework's own suite compiles none.
        assert_eq!(
            suites_json(&affected_suites(&[PathBuf::from("xtask/src/main.rs")])),
            serde_json::json!([
                job("panel-web-1-of-2", "panel-web", "1/2", panel, 30),
                job("panel-web-2-of-2", "panel-web", "2/2", panel, 30),
                job(
                    "game",
                    "game",
                    "1/1",
                    "gradle gradle-outputs sccache cargo-builds",
                    30
                ),
                job("playtest", "playtest", "1/1", "gradle gradle-outputs", 15),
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
                    "caches": "gradle gradle-outputs flutter frame-vectors panel-builders",
                    "seeds": true,
                },
                {
                    "job": "backend",
                    "areas": ["backend"],
                    "caches": "frame-vectors sccache",
                    "seeds": true,
                },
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
                    "caches": "gradle flutter gradle-outputs panel-builders",
                },
                // The app's tests take as long as the rest of the panel's steps together, so
                // they run beside them.
                {
                    "job": "panel-app",
                    "areas": ["panel-app"],
                    "caches": "gradle flutter frame-vectors gradle-outputs panel-builders",
                },
            ])
        );
    }

    #[test]
    fn one_heavy_turn_analyzes_the_panel_and_its_nested_packages() {
        let analyses: Vec<_> = select(&[Area::Panel])
            .into_iter()
            .filter(|step| step.name.ends_with("analyze"))
            .map(|step| (step.name, step.heavy, step.generates))
            .collect();
        assert_eq!(analyses, [("panel:analyze", true, PANEL_SOURCES)]);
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

    #[test]
    fn only_generating_without_areas_selects_every_source() {
        assert_eq!(sources(&[]), generate::ALL);
        assert_eq!(sources(&[Area::Components, Area::Quality]), ["protocol"]);
        assert!(sources(&[Area::Quality, Area::Docs]).is_empty());
    }

    #[test]
    fn generating_for_areas_that_read_no_generated_source_runs_nothing() {
        let root = TempRoot::new();
        generate(&root.ctx, &[Area::Quality, Area::Docs]).unwrap();
        assert!(!root.path(".xtask").exists());
    }

    /// Only the seeding jobs save caches, so a cache none of them fills is one every run misses.
    #[test]
    fn a_seeding_job_fills_every_cache_another_runner_restores() {
        let jobs: Vec<_> = select(&[]).iter().filter_map(|it| it.area.job()).collect();
        // The seeding components job keeps the finished builds of the stack it builds (ci.yml).
        let seeded: Vec<_> = jobs
            .iter()
            .filter(|job| job.seeds)
            .flat_map(|job| job.caches)
            .chain(&["cargo-builds"])
            .collect();
        let restored = jobs.iter().flat_map(|job| job.caches);
        for cache in restored.chain(SUITES.iter().flat_map(|suite| suite.caches)) {
            assert!(seeded.contains(&cache), "no seeding job fills {cache}");
        }
    }

    #[test]
    fn a_change_lists_only_the_jobs_of_the_areas_it_affects() {
        let panel = affected(select(&[]), &[PathBuf::from("panel/lib/a.dart")]);
        assert_eq!(
            jobs_json(&panel),
            serde_json::json!([
                {
                    "job": "panel",
                    "areas": ["panel"],
                    "caches": "gradle flutter gradle-outputs panel-builders",
                },
                {
                    "job": "panel-app",
                    "areas": ["panel-app"],
                    "caches": "gradle flutter frame-vectors gradle-outputs panel-builders",
                },
                {"job": "fast", "areas": ["quality"], "caches": ""},
            ])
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
    fn a_panel_change_runs_the_panel_and_the_project_rules_only() {
        assert_eq!(
            area_names(&affected(select(&[]), &[PathBuf::from("panel/lib/a.dart")])),
            BTreeSet::from(["panel", "panel-app", "quality"].map(String::from))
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
            None,
            Reuse::default(),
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
            None,
            Reuse::default(),
        );
        let run = results::read(&root.path(".xtask/results/steps/test-passes.json")).unwrap();
        assert!(passed);
        assert_eq!(run.cases[0].attempts[0].outcome, Outcome::Passed);
    }

    /// A repository with a panel file, whose runs of a step append to `runs`.
    fn proving() -> TempRoot {
        let mut root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", "/logs\n/shared\n/runs\n/.xtask\n");
        root.write("panel/a.dart", "a");
        root.ctx.shared = Some(root.path("shared"));
        root
    }

    fn check(root: &TempRoot, script: &'static str, reuse: Reuse) -> bool {
        let step = Step {
            area: Area::Panel,
            ..shell("test:proven", script)
        };
        let proofs = Proofs::of(&root.ctx);
        run_step(
            &root.ctx,
            &step,
            &root.dir("logs"),
            "commit",
            proofs.as_ref(),
            reuse,
        )
    }

    #[test]
    fn the_status_is_proven_once_every_affected_check_passed_against_that_base() {
        let mut root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", "/shared\n");
        root.ctx.shared = Some(root.path("shared"));
        root.commit("feat: start");
        root.git(&["add", "."]);
        root.commit("feat: more");
        root.write("commit-scopes.json", "{}");
        let open = |base| status(&root.ctx, Some(base)).map_err(|error| error.to_string());
        assert_eq!(
            open("HEAD").unwrap_err(),
            "not proven yet; run `XTASK_BASE=HEAD cargo xtask check xtask quality`"
        );

        let proofs = Proofs::of(&root.ctx).unwrap();
        for step in select(&[Area::Xtask, Area::Quality]) {
            let inputs = Inputs::against(&root.ctx, step, Some("HEAD")).unwrap();
            let proof = Proof {
                step: step.name.to_owned(),
                fingerprint: inputs.fingerprint(),
                passed: true,
                finished_at_secs: proof::now_secs(),
                took_millis: 1,
                ran_in: "work".to_owned(),
                log: None,
            };
            proofs.save(&proof).unwrap();
        }
        assert_eq!(open("HEAD"), Ok(()));
        assert_eq!(
            open("HEAD~1").unwrap_err(),
            "not proven yet; run `XTASK_BASE=HEAD~1 cargo xtask check quality`",
            "the project rules judged another change"
        );
    }

    #[test]
    fn a_harness_result_depends_on_every_file_its_tests_open() {
        for path in [
            "xtask/src/graph.rs",
            "commit-scopes.json",
            "secretspec.toml",
            "services/settings.gradle.kts",
            "backend/Cargo.toml",
            "panel/pubspec.yaml",
            "panel/integration_test/scenario_times.toml",
            ".github/workflows/ci.yml",
        ] {
            assert!(shell("xtask:test", "true").reads_file(path), "{path}");
        }
    }

    fn runs(root: &TempRoot) -> usize {
        fs::read_to_string(root.path("runs")).map_or(0, |runs| runs.lines().count())
    }

    #[test]
    fn a_step_runs_again_only_for_other_files_or_when_asked() {
        const PASS: &str = "echo run >> runs";
        let root = proving();
        assert!(check(&root, PASS, Reuse::default()));
        assert!(check(&root, PASS, Reuse::default()));
        assert_eq!(runs(&root), 1);

        root.write("panel/a.dart", "b");
        assert!(check(&root, PASS, Reuse::default()));
        assert_eq!(runs(&root), 2);

        let again = Reuse {
            rerun: true,
            ..Reuse::default()
        };
        assert!(check(&root, PASS, again));
        assert_eq!(runs(&root), 3);
    }

    #[test]
    fn a_failure_is_never_reused() {
        const FAIL: &str = "echo run >> runs; exit 1";
        let root = proving();
        assert!(!check(&root, FAIL, Reuse::default()));
        assert!(!check(&root, FAIL, Reuse::default()));
        assert_eq!(runs(&root), 2);
    }

    #[test]
    fn a_step_whose_files_change_while_it_runs_proves_nothing() {
        let root = proving();
        assert!(!check(&root, "echo b > panel/a.dart", Reuse::default()));
        // The files are what the first run left, which no run has seen whole.
        assert!(check(&root, "echo run >> runs", Reuse::default()));
        assert_eq!(runs(&root), 1);
    }

    #[test]
    fn each_run_keeps_a_log_of_its_own() {
        let root = proving();
        check(&root, "echo first; exit 1", Reuse::default());
        thread::sleep(Duration::from_millis(5));
        check(&root, "echo second; exit 1", Reuse::default());
        let logs: Vec<_> = fs::read_dir(root.path("logs/earlier/test-proven"))
            .unwrap()
            .map(|log| fs::read_to_string(log.unwrap().path()).unwrap())
            .collect();
        assert_eq!(logs.len(), 2);
        assert!(logs.iter().any(|log| log.contains("first\n")));
    }

    #[test]
    fn a_step_waits_for_the_one_it_needs_and_others_still_run() {
        let steps = [
            shell("analyze", "false"),
            Step {
                after: Some("analyze"),
                ..shell("tests", "true")
            },
            shell("other", "true"),
        ];
        let ran = std::cell::RefCell::new(Vec::new());
        let failed = failures_in_order(steps.iter().collect(), &|step| {
            ran.borrow_mut().push(step.name);
            step.name != "analyze"
        });
        assert_eq!(failed, ["analyze", "tests"]);
        assert_eq!(ran.into_inner(), ["analyze", "other"]);
    }

    #[test]
    fn a_step_comes_after_one_of_its_weight_listed_before_it() {
        for (index, step) in CHECKS.iter().enumerate() {
            if let Some(after) = step.after {
                let earlier = CHECKS[..index].iter().find(|it| it.name == after);
                assert!(
                    earlier.is_some_and(|it| it.heavy == step.heavy),
                    "{} after {after}",
                    step.name
                );
            }
        }
    }
}

#[cfg(test)]
mod focus_tests {
    use super::*;

    #[test]
    fn suggests_the_latest_edit_with_quality_without_changing_the_requested_steps() {
        let all = select(&[]);
        assert_eq!(
            focus(&all, &["xtask/src/lock.rs".into(), "tools/queue.md".into()]).as_deref(),
            Some("cargo xtask check xtask quality")
        );
        let hint = focus(&all, &[std::path::PathBuf::from("services/example.kt")]);
        assert_eq!(hint.as_deref(), Some("cargo xtask check services quality"));
        assert_eq!(focus(&all, &["skir-src/shared.skir".into()]), None);
        assert_eq!(
            focus(
                &select(&[Area::Services, Area::Quality]),
                &["services/foo.kt".into()]
            ),
            None
        );
    }
}
