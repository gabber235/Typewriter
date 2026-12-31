//! Every check as data: what [`crate::ready`] runs before a merge and what the night runs in full.
//! Each step is one program invocation or one native function.
//!
//! A `generate` step runs first whenever a selected step reads generated sources and one of the
//! generators they need is stale; the light steps then run in parallel, and beside them the heavy
//! steps one after another, each under the machine wide [`HeavyTurn`]. Every step runs as a
//! process in its own group, native steps as `xtask step <name>`, so an interrupt stops everything
//! the step started. Every step writes its output to `.xtask/logs/<step>.log` and its `TestRun` to
//! `.xtask/results/steps/<step>.json`. A step has no time budget of its own: a slow machine is no
//! failure, and CI gives each job one timeout. A result is kept with a fingerprint of the files the
//! step read ([`crate::proof`]), so the same files are not checked twice on one machine, and a step
//! whose files changed while it ran proves nothing and fails. On failure the terminal shows only the step, why it
//! failed and the last lines of its log.

use std::collections::BTreeSet;
use std::fs::{self, File};
use std::io::Write;
use std::os::fd::AsFd as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use anyhow::{Context as _, Result, bail};
use clap::ValueEnum;

use crate::junit;
use crate::lock::HeavyTurn;
use crate::process::{self, Group};
use crate::proof::{self, Inputs, Proof, Proofs};
use crate::results::{self, Attempt, AttemptPolicy, Failure, Outcome, RunEnd, TestCase, TestRun};
use crate::short_list::Part;
use crate::skirout::base::harness::v1::test_run::Runner;
use crate::{
    CommandExt as _, Context, components, database, display, docs, generate, gitops, panel, ready,
    review, services, unit_tests,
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
}

/// The checks of one kind of source.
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

    /// The path prefixes whose changes this area checks, beyond [`EVERY_AREA`].
    fn paths(self) -> &'static [&'static str] {
        match self {
            Self::Services => &["services/"],
            // Only the night measures it.
            Self::RealmScale => &[],
            Self::Backend | Self::Components | Self::Gitops => &["backend/"],
            Self::Panel | Self::PanelApp => &["panel/"],
            Self::Docs => &[DOCS_SITE],
            // The project rules scan every source the other areas check.
            Self::Quality => &[
                "services/",
                "backend/",
                "panel/",
                "xtask/",
                "rules/",
                "rule-tests/",
                "sgconfig.yml",
            ],
            Self::Xtask => &["xtask/", "harness/", ".github/", "commit-scopes.json"],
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

/// What ends the kept result of every step although a change there selects only the harness's own checks:
/// the lists of tests that run and that gate, and the code that says how a step runs and what passes.
const HOW_STEPS_RUN: &[&str] = &[
    "harness/",
    "xtask/src/graph.rs",
    "xtask/src/generate.rs",
    "xtask/src/unit_tests.rs",
    "xtask/src/services.rs",
    "xtask/src/panel.rs",
    "xtask/src/components.rs",
    "xtask/src/database.rs",
    "xtask/src/gitops.rs",
    "xtask/src/docs.rs",
];

/// Path prefixes whose changes affect every area: the toolchain, and the protocol and generator whose
/// output every area compiles.
///
/// Not the harness or CI. Their own tests prove them, and every part runs with them right after the
/// merge. Every result of every area went stale with each edit to them, which made a fix of the harness
/// the slowest change of all.
const EVERY_AREA: &[&str] = &[
    ".cargo/",
    "devenv.",
    "nix/",
    "skir-src/",
    "skir.yml",
    "package.json",
    "bun.lock",
    "services/protocol/",
];

/// What the services steps read: the Skir types, the SDK fixtures and the frame vectors the
/// messaging tests assemble. None needs Flutter. What a single test reads beyond them is in
/// [`TEST_SOURCES`].
const SERVICES_SOURCES: &[&str] = &["protocol", "sdk-fixtures", "frame-vectors"];

/// What single Kotlin tests read beyond [`SERVICES_SOURCES`], by their unit. The panel writes these
/// fixtures, so only a run of this test starts Flutter and writes the example realm.
const TEST_SOURCES: &[(&str, &[&str])] = &[(
    ":realm com.typewritermc.realm.edit.PanelCreationCommitTest",
    &["creation-fixtures"],
)];

/// What the backend steps read: the Skir types and the frame vectors the framer is checked
/// against.
const BACKEND_SOURCES: &[&str] = &["protocol", "frame-vectors"];

/// What the panel steps read: the widgetbook's sources, which build on the testkit's, the panel's,
/// the SDK fixtures and the Skir types.
const PANEL_SOURCES: &[&str] = &["panel/widgetbook"];
/// What the panel app's tests read: the testkit's sources, which build on the panel's, the SDK
/// fixtures and the Skir types, and the frame vectors its framing tests read.
const PANEL_APP_SOURCES: &[&str] = &["panel/testkit", "frame-vectors"];
/// What the panel's short list and edited tests read: those of all three packages.
const PANEL_TEST_SOURCES: &[&str] = &["panel/widgetbook", "frame-vectors"];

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
    pub when: When,
    /// Whether what it does depends on the change since the base commit and not on the files alone.
    pub judges_change: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum When {
    /// Before a merge, in place of a [`When::Night`] step that takes longer.
    Merge,
    /// At night and before a release: every test, in its full form.
    Night,
    Always,
}

pub enum Run {
    /// `program args` in `cwd`, relative to the repository root.
    Program {
        cwd: &'static str,
        program: &'static str,
        args: &'static [&'static str],
    },
    /// Harness code, whose output goes to the step's log.
    Native {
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
        when: When::Always,
        judges_change: false,
    }
}

impl Step {
    /// Compiles or otherwise saturates the machine, so it waits for the heavy turn.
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

    /// Every test of its area; [`When::Merge`] steps run the ones worth waiting for.
    const fn at_night(mut self) -> Self {
        self.when = When::Night;
        self
    }

    const fn reads(mut self, generates: &'static [&'static str]) -> Self {
        self.generates = generates;
        self
    }

    /// The generators whose output it reads for the change as it is now: [`Self::generates`], and
    /// what the tests it runs read beyond them.
    pub fn sources(&self, ctx: &Context) -> Result<Vec<&'static str>> {
        let mut sources = self.generates.to_vec();
        if self.area == Area::Services && self.when != When::Merge {
            // It hands Gradle every test, past [`unit_tests::run`].
            sources.extend(TEST_SOURCES.iter().flat_map(|(_, sources)| *sources));
        } else {
            let units = ready::units_of(ctx, self.name)?;
            sources.extend(sources_of_units(units.iter().map(String::as_str)));
        }
        Ok(sources)
    }

    /// Whether what the step finds can depend on the file `path`: the files whose changes select its
    /// area, and those its area only reads.
    pub fn reads_file(&self, path: &str) -> bool {
        // The project rules scan every source, Markdown too.
        self.area == Area::Quality
            || (!documents(path)
                && HOW_STEPS_RUN
                    .iter()
                    .chain(EVERY_AREA)
                    .chain(self.area.paths())
                    .chain(self.area.also_reads())
                    .any(|prefix| path.starts_with(prefix)))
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
        when: When::Always,
        judges_change: false,
    }
}

/// The name of the step that generates sources, `xtask step generate <generator>...`.
const GENERATE: &str = "generate";

/// A step that runs only before a merge: heavy, and after `after`.
const fn before_merge(
    name: &'static str,
    area: Area,
    run: fn(&Context, &File) -> Result<()>,
    generates: &'static [&'static str],
    after: Option<&'static str>,
) -> Step {
    Step {
        name,
        area,
        run: Run::Native { run },
        heavy: true,
        generates,
        junit: None,
        after,
        when: When::Merge,
        judges_change: after.is_some(),
    }
}

pub const KOTLIN_COMPILE: &str = "kotlin:compile";
const PANEL_ANALYZE: &str = "panel:analyze";

pub const CHECKS: &[Step] = &[
    before_merge(
        KOTLIN_COMPILE,
        Area::Services,
        services::compile,
        SERVICES_SOURCES,
        None,
    ),
    before_merge(
        "kotlin:edited",
        Area::Services,
        |ctx, log| ready::edited(ctx, Part::Kotlin, log),
        SERVICES_SOURCES,
        Some(KOTLIN_COMPILE),
    ),
    before_merge(
        "kotlin:short-list",
        Area::Services,
        |ctx, log| ready::short_list(ctx, Part::Kotlin, log),
        SERVICES_SOURCES,
        Some(KOTLIN_COMPILE),
    ),
    // The root `check` includes the imprint build.
    Step {
        name: "services",
        area: Area::Services,
        run: Run::Native {
            run: services::check,
        },
        heavy: true,
        generates: SERVICES_SOURCES,
        junit: Some("services"),
        after: None,
        when: When::Night,
        judges_change: false,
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
    .junit("services/runtime/realm")
    .at_night(),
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
            run: database::step,
        },
        heavy: false,
        generates: &[],
        junit: None,
        after: None,
        when: When::Always,
        judges_change: false,
    },
    Step {
        name: "components",
        area: Area::Components,
        run: Run::Native {
            run: components::step,
        },
        heavy: true,
        generates: &["protocol"],
        junit: None,
        after: None,
        when: When::Always,
        judges_change: false,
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
        name: PANEL_ANALYZE,
        area: Area::Panel,
        run: Run::Native {
            run: panel::analyze,
        },
        heavy: true,
        generates: PANEL_SOURCES,
        junit: None,
        after: None,
        when: When::Always,
        judges_change: false,
    },
    before_merge(
        "panel:edited",
        Area::Panel,
        |ctx, log| ready::edited(ctx, Part::Panel, log),
        PANEL_TEST_SOURCES,
        Some(PANEL_ANALYZE),
    ),
    before_merge(
        "panel:short-list",
        Area::Panel,
        |ctx, log| ready::short_list(ctx, Part::Panel, log),
        PANEL_TEST_SOURCES,
        Some(PANEL_ANALYZE),
    ),
    program("panel:app", Area::PanelApp, "panel", "flutter", &["test"])
        .heavy()
        .reads(PANEL_APP_SOURCES)
        .after(PANEL_ANALYZE)
        .at_night(),
    program(
        "panel:testkit",
        Area::Panel,
        "panel/testkit",
        "flutter",
        &["test"],
    )
    .heavy()
    .reads(PANEL_SOURCES)
    .after(PANEL_ANALYZE)
    .at_night(),
    program(
        "panel:widgetbook",
        Area::Panel,
        "panel/widgetbook",
        "flutter",
        &["test"],
    )
    .heavy()
    .reads(PANEL_SOURCES)
    .after(PANEL_ANALYZE)
    .at_night(),
    Step {
        name: "gitops",
        area: Area::Gitops,
        run: Run::Native {
            run: gitops::gitops,
        },
        heavy: false,
        // The subscription ConfigMaps it validates are tracked deployment manifests.
        generates: &[],
        junit: None,
        after: None,
        when: When::Always,
        judges_change: false,
    },
    // One native step: the install must finish before validate and build, and steps run in
    // parallel.
    Step {
        name: "docs",
        area: Area::Docs,
        run: Run::Native { run: docs::check },
        heavy: false,
        // The site reads only its own sources.
        generates: &[],
        junit: None,
        after: None,
        when: When::Always,
        judges_change: false,
    },
    Step {
        name: "quality",
        area: Area::Quality,
        run: Run::Native { run: review::gate },
        heavy: false,
        // The rules read tracked sources only; generated output is ignored.
        generates: &[],
        junit: None,
        after: None,
        when: When::Always,
        judges_change: true,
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

/// The steps of `areas` that hold for every test, or of every area when `areas` is empty.
pub fn select(areas: &[Area]) -> Vec<&'static Step> {
    at(When::Night, areas)
}

/// The steps of `areas` that run before a merge.
pub fn before(areas: &[Area]) -> Vec<&'static Step> {
    at(When::Merge, areas)
}

fn at(when: When, areas: &[Area]) -> Vec<&'static Step> {
    CHECKS
        .iter()
        .filter(|step| step.when == When::Always || step.when == when)
        .filter(|step| areas.is_empty() || areas.contains(&step.area))
        .collect()
}

/// The `steps` whose area a change to `paths` affects, by path prefix. Markdown outside the
/// documentation site documents the code and affects no area, so a change of only such Markdown
/// selects nothing.
pub fn affected<'a>(steps: Vec<&'a Step>, paths: &[PathBuf]) -> Vec<&'a Step> {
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

/// The generators whose output `steps` read, each once, in the order the steps name them.
fn generators(steps: &[&Step]) -> Vec<&'static str> {
    each_once(steps.iter().flat_map(|step| step.generates).copied())
}

fn each_once(names: impl IntoIterator<Item = &'static str>) -> Vec<&'static str> {
    let mut once = Vec::new();
    for name in names {
        if !once.contains(&name) {
            once.push(name);
        }
    }
    once
}

/// The generators whose output `units` read beyond that of their part.
pub fn sources_of_units<'a>(units: impl IntoIterator<Item = &'a str>) -> Vec<&'static str> {
    let units: Vec<&str> = units.into_iter().collect();
    TEST_SOURCES
        .iter()
        .filter(|(unit, _)| units.contains(unit))
        .flat_map(|(_, sources)| *sources)
        .copied()
        .collect()
}

/// The generators whose output every test of `part` is built from, see [`sources_of_units`].
pub fn sources_of(part: Part) -> Vec<&'static str> {
    sources(match part {
        Part::Kotlin => &[Area::Services],
        Part::Panel => &[Area::Panel, Area::PanelApp],
    })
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
    generate::generate(ctx, &sources)
}

/// A step that did not pass.
#[derive(Debug, PartialEq, Eq)]
pub struct Failed {
    pub step: &'static str,
    /// The end of its log, or why it did not run.
    pub why: String,
    pub log: Option<PathBuf>,
}

/// Runs `steps`, printing one line per finished step, and returns those that failed in the order of
/// `steps`. An interrupt stops every running step and every step still waiting for its turn.
pub fn run(ctx: &Context, steps: &[&'static Step], reuse: Reuse) -> Result<Vec<Failed>> {
    process::install_interrupt_handler();
    let logs = ctx.root.join(".xtask/logs");
    fs::create_dir_all(&logs).with_context(|| format!("cannot create {}", logs.display()))?;
    let commit = ctx
        .tool(".", "git", &["rev-parse", "HEAD"])
        .output_text()?
        .trim()
        .to_owned();
    let proofs = Proofs::of(ctx);
    let run = |step: &Step| run_step(ctx, step, &logs, &commit, proofs.as_ref(), reuse);
    let mut needed = Vec::new();
    for step in steps {
        needed.extend(step.sources(ctx)?);
    }
    let generators = each_once(needed);
    if !generators.is_empty()
        && !generate::is_up_to_date(ctx, &generators)?
        && let Err(failed) = run(&generate_step(generators))
    {
        return Ok(vec![failed]);
    }
    let mut failed = thread::scope(|scope| {
        let (heavy, light): (Vec<&'static Step>, Vec<&'static Step>) =
            steps.iter().partition(|step| step.heavy);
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
                    names
                        .into_iter()
                        .map(|step| Failed {
                            step,
                            why: "the harness panicked".to_owned(),
                            log: None,
                        })
                        .collect()
                })
            })
            .collect::<Vec<_>>()
    });
    failed.sort_by_key(|failed| steps.iter().position(|step| step.name == failed.step));
    Ok(failed)
}

/// Runs the steps `select` names until each has passed with the files as they are now, or one failed. Returns
/// the steps of the last look and the failed ones.
pub fn run_until_current(
    ctx: &Context,
    select: &dyn Fn() -> Result<Vec<&'static Step>>,
    reuse: Reuse,
) -> Result<(Vec<&'static Step>, Vec<Failed>)> {
    let mut steps = select()?;
    let mut failed = run(ctx, &steps, reuse)?;
    let mut repeated = BTreeSet::new();
    while let Some(proofs) = Proofs::of(ctx).filter(|_| failed.is_empty()) {
        // An edit made while a heavy step waited for its turn came after the light ones had run.
        steps = select()?;
        let mut outdated = Vec::new();
        for step in &steps {
            let now = Inputs::of(ctx, step)?.fingerprint();
            let passed = proofs
                .find(step.name, &now)
                .is_some_and(|proof| proof.passed);
            // One that already ran again for these files passed, but its result could not be kept.
            if !passed && repeated.insert((step.name, now)) {
                outdated.push(*step);
            }
        }
        if outdated.is_empty() {
            break;
        }
        eprintln!("The files changed since some groups ran, so those run again.");
        failed = run(ctx, &outdated, Reuse::default())?;
    }
    Ok((steps, failed))
}

/// Runs `steps` one after another and names those that failed. A step whose `after` step failed is
/// not run and counts as failed, since nothing is known about it.
fn failures_in_order(steps: Vec<&Step>, run: &dyn Fn(&Step) -> Result<(), Failed>) -> Vec<Failed> {
    let mut failed: Vec<Failed> = Vec::new();
    for step in steps {
        let earlier = step
            .after
            .filter(|earlier| failed.iter().any(|it| it.step == *earlier));
        let outcome = match earlier {
            Some(earlier) => {
                eprintln!("{:<26} NOT RUN: {earlier} failed", step.name);
                Err(Failed {
                    step: step.name,
                    why: format!("it waits for {earlier}"),
                    log: None,
                })
            }
            None => run(step),
        };
        failed.extend(outcome.err());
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
    // Tests that failed here run again even when nothing changed since they last passed elsewhere.
    let reuse = Reuse {
        rerun: reuse.rerun || ready::has_open_failures(ctx, step.name)?,
    };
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

/// Whether the step `name` already passed on this machine with the files as they are now.
pub fn has_passed(ctx: &Context, name: &str) -> Result<bool> {
    let (Some(step), Some(proofs)) = (CHECKS.iter().find(|it| it.name == name), Proofs::of(ctx))
    else {
        return Ok(false);
    };
    let known = known(ctx, step, Some(&proofs), Reuse::default())?;
    Ok(known.is_some_and(|(_, proof)| proof.is_some()))
}

/// Says that `step` needs no run, because it passed with the same files.
fn report_known(step: &Step, proof: &Proof) -> Result<(), Failed> {
    println!("{:<26} ok     already passed {}", step.name, proof.when());
    Ok(())
}

/// Runs one step, records its `TestRun` and reports it.
fn run_step(
    ctx: &Context,
    step: &Step,
    logs: &Path,
    commit: &str,
    proofs: Option<&Proofs>,
    reuse: Reuse,
) -> Result<(), Failed> {
    let name = step.name.replace(':', "-");
    let log = logs.join(format!("{name}.log"));
    // Asked before joining the line, which can take longer than the step.
    let asked = known(ctx, step, proofs, reuse);
    if let Ok(Some((_, Some(proof)))) = &asked {
        return report_known(step, proof);
    }
    // Held until this step is over, so another worktree with the same files waits for its result.
    let _claim = match (&asked, proofs) {
        (Ok(Some((inputs, _))), Some(proofs)) if !reuse.rerun => {
            proofs.claim(step.name, &inputs.fingerprint()).ok()
        }
        _ => None,
    };
    if let Ok(Some((_, Some(proof)))) = known(ctx, step, proofs, reuse) {
        return report_known(step, &proof);
    }
    let lock = step
        .heavy
        .then(|| HeavyTurn::acquire(step.name))
        .transpose();
    let queued = match &lock {
        Ok(Some(lock)) => lock.queued(),
        _ => Duration::ZERO,
    };
    // The files as they are when the step starts, not when it joined the line: an edit made while it
    // waited can need new generated sources, and another worktree may have proven the same files.
    let settled = match &lock {
        Ok(Some(_)) => step
            .sources(ctx)
            .and_then(|sources| generate::step(ctx, None, &sources)),
        _ => Ok(()),
    };
    let before = match settled.and_then(|()| known(ctx, step, proofs, reuse)) {
        Ok(Some((_, Some(proof)))) => {
            if let Ok(Some(mut lock)) = lock {
                lock.record_outcome(true);
            }
            return report_known(step, &proof);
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
                match (outcome, record_proof(ctx, proofs, &before, result)) {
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
    report(step, outcome, queued, elapsed, &log)
}

/// A step that ran to its end.
struct Finished<'a> {
    step: &'a Step,
    passed: bool,
    took: Duration,
    log: Option<PathBuf>,
}

/// Records what the step found about the files `before` it ran. Fails without recording when they
/// changed while it ran: it then read some files as they were and some as they are.
fn record_proof(ctx: &Context, proofs: &Proofs, before: &Inputs, finished: Finished) -> Result<()> {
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
    Ok(())
}

/// Copies a finished run's log to where the next run does not overwrite it, and forgets the oldest.
/// None when it cannot, since the log only helps a reader.
pub fn keep_log(log: &Path, started_at: SystemTime) -> Option<PathBuf> {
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

/// Runs the step as a process in its own group and stops the whole group when the step exits or
/// the harness is interrupted.
fn execute(ctx: &Context, step: &Step, log: &Path) -> Result<()> {
    let mut file = unit_tests::log(log)?;
    let mut command = match &step.run {
        Run::Program { cwd, program, args } => {
            let mut command = ctx.tool(cwd, program, args);
            if *program == "flutter" && *args == ["test"] {
                command.arg(panel::test_concurrency(&[]));
            }
            writeln!(file, "$ cd {cwd} && {}", display(&command))?;
            command
        }
        Run::Native { .. } => {
            let mut command = Command::new(process::this_program()?);
            command.args(["step", step.name]).current_dir(&ctx.root);
            command
        }
        Run::Generate(generators) => {
            let mut command = Command::new(process::this_program()?);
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
) -> Result<(), Failed> {
    let seconds = elapsed.as_secs_f32();
    // Its own time first, so a wait for another build never reads as a slow step.
    let queued = if queued < Duration::from_secs(1) {
        String::new()
    } else {
        format!(" after waiting {:.1} s", queued.as_secs_f32())
    };
    match outcome {
        Ok(()) => {
            println!("{:<26} ok     {seconds:>6.1} s{queued}", step.name);
            Ok(())
        }
        Err(error) => {
            println!("{:<26} FAILED {seconds:>6.1} s{queued}", step.name);
            let mut why = format!("{error:#}");
            for line in process::log_tail(log, FAILURE_TAIL) {
                why.push_str(&format!("\n  {line}"));
            }
            Err(Failed {
                step: step.name,
                why,
                log: Some(log.to_owned()),
            })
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
    use super::*;
    use crate::test_support::{TempRoot, area_names, failure_message, shell};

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
            ["protocol", "sdk-fixtures", "frame-vectors"]
        );
    }

    const CREATION: &str = ":realm com.typewritermc.realm.edit.PanelCreationCommitTest";

    #[test]
    fn only_the_test_that_commits_the_panels_creation_needs_its_fixtures() {
        assert_eq!(sources_of_units([CREATION]), ["creation-fixtures"]);
        assert!(sources_of_units([":realm com.typewritermc.realm.edit.FieldEditTest"]).is_empty());
        assert!(sources_of_units([]).is_empty());
    }

    /// A Kotlin step before a merge picks its tests and runs them through [`unit_tests::run`], which
    /// generates what they read. Any other one hands Gradle every test, so it has to ask for all of it.
    #[test]
    fn a_step_that_runs_every_kotlin_test_brings_what_any_of_them_reads_up_to_date() {
        let root = TempRoot::new();
        let whole: Vec<&Step> = CHECKS
            .iter()
            .filter(|step| step.area == Area::Services && step.when != When::Merge)
            .collect();
        assert!(whole.iter().any(|step| step.name == "services"));
        for step in whole {
            let sources = step.sources(&root.ctx).unwrap();
            for source in TEST_SOURCES.iter().flat_map(|(_, sources)| *sources) {
                assert!(sources.contains(source), "{} misses {source}", step.name);
            }
        }
        // What every Kotlin run brings up to date still leaves them out.
        for source in TEST_SOURCES.iter().flat_map(|(_, sources)| *sources) {
            assert!(!sources(&[Area::Services]).contains(source), "{source}");
            assert!(!sources_of(Part::Kotlin).contains(source), "{source}");
        }
    }

    /// Another reader, or a new name for this one, would run on fixtures nobody brought up to date.
    #[test]
    fn every_kotlin_test_that_opens_the_creation_fixtures_is_known_to_need_them() {
        let ctx = Context::new();
        let mut readers = BTreeSet::new();
        for path in review::change::working_paths(&ctx).unwrap() {
            let Some(file) = path.to_str().filter(|it| it.starts_with("services/")) else {
                continue;
            };
            // A tracked file that was deleted holds nothing.
            let Ok(text) = fs::read_to_string(ctx.root.join(file)) else {
                continue;
            };
            if !text.contains("panelCreationFixture") && !text.contains("/creation/") {
                continue;
            }
            let units = ready::units_in(&ctx, Part::Kotlin, &path).unwrap();
            // The helper that opens them, which only tests call.
            assert!(
                !units.is_empty() || file.ends_with("/realm/testing/FixtureCatalog.kt"),
                "{file} reads the creation fixtures"
            );
            readers.extend(units);
        }
        assert_eq!(readers, BTreeSet::from([CREATION.to_owned()]));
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
    fn a_harness_change_runs_its_own_checks_and_a_toolchain_change_every_area() {
        let areas = |path: &str| area_names(&affected(select(&[]), &[PathBuf::from(path)]));
        assert_eq!(
            areas("xtask/src/graph.rs"),
            BTreeSet::from(["quality", "xtask"].map(String::from))
        );
        assert_eq!(
            areas(".github/workflows/ci.yml"),
            BTreeSet::from(["xtask"].map(String::from))
        );
        assert_eq!(areas("devenv.lock"), area_names(&select(&[])));
    }

    #[test]
    fn a_result_outlives_an_edit_to_the_harness_but_not_to_how_steps_run() {
        let step = Step {
            area: Area::Panel,
            ..shell("panel:short-list", "true")
        };
        assert!(!step.reads_file("xtask/src/deploy.rs"));
        for path in HOW_STEPS_RUN {
            assert!(step.reads_file(path), "{path}");
            assert!(
                path.ends_with('/')
                    || Path::new(env!("CARGO_MANIFEST_DIR"))
                        .join("..")
                        .join(path)
                        .is_file(),
                "{path} is gone"
            );
        }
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
        let outcome = run_step(
            &root.ctx,
            &shell("test:fails", "exit 3"),
            &root.dir("logs"),
            "commit",
            None,
            Reuse::default(),
        );
        let run = results::read(&root.path(".xtask/results/steps/test-fails.json")).unwrap();
        assert!(outcome.is_err());
        assert_eq!(run.cases[0].id, "test:fails");
        assert!(failure_message(&run.cases[0].attempts[0].outcome).contains("exit status: 3"));
    }

    #[test]
    fn a_passing_step_records_its_pass() {
        let root = TempRoot::new();
        let outcome = run_step(
            &root.ctx,
            &shell("test:passes", "true"),
            &root.dir("logs"),
            "commit",
            None,
            Reuse::default(),
        );
        let run = results::read(&root.path(".xtask/results/steps/test-passes.json")).unwrap();
        assert!(outcome.is_ok());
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
        .is_ok()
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

        assert!(check(&root, PASS, Reuse { rerun: true }));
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
    fn an_edit_while_another_step_waits_runs_the_finished_steps_again() {
        let root = proving();
        root.git(&["add", "."]);
        root.git(&["commit", "--quiet", "-m", "start"]);
        let quick: &'static Step = Box::leak(Box::new(Step {
            area: Area::Panel,
            ..shell("quick", "echo run >> runs")
        }));
        // Stands in for a step whose turn comes late: the edit follows the quick step's result.
        let slow: &'static Step = Box::leak(Box::new(Step {
            area: Area::Backend,
            ..shell(
                "slow",
                "until ls shared/proofs/quick/*.json; do sleep 0.01; done; echo b > panel/a.dart",
            )
        }));
        let (steps, failed) =
            run_until_current(&root.ctx, &|| Ok(vec![quick, slow]), Reuse::default()).unwrap();
        assert_eq!((steps.len(), failed), (2, Vec::new()));
        assert_eq!(runs(&root), 2);
        let proofs = Proofs::of(&root.ctx).unwrap();
        let now = Inputs::of(&root.ctx, quick).unwrap().fingerprint();
        assert!(proofs.find("quick", &now).is_some_and(|it| it.passed));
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
        let failed: Vec<_> = failures_in_order(steps.iter().collect(), &|step| {
            ran.borrow_mut().push(step.name);
            if step.name == "analyze" {
                return Err(Failed {
                    step: step.name,
                    why: String::new(),
                    log: None,
                });
            }
            Ok(())
        })
        .into_iter()
        .map(|failed| failed.step)
        .collect();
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
