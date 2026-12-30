//! `cargo xtask e2e`: the end to end suites. Each suite starts the worktree's panel stack, drives
//! the panel's `integration_test` scenarios through `flutter drive` inside the evidence recorder
//! and writes their `TestRun`, every attempt included, to `.xtask/results/<suite>`, where
//! `cargo xtask evidence stage` and whoever debugs a failure read it. Each attempt runs every
//! drive of the suite's [`Target`]; a drive keeps its clips, screenshots and stamped output in its own folder of
//! `attempts/<n>/` beside the run file, which the attempt records (`Attempt.folder`), and a
//! failed attempt also leaves a local failure folder there ([`failures`]). `--only` selects scenarios and `--repeat` runs each of
//! them an exact number of times, to hunt a flaky scenario; `--shard 2/3` runs one part of a
//! panel suite split over several runners ([`Shard`]) by its scenarios' measured times, which a
//! whole run with `--record-times` refreshes ([`times`]), and `--as-ci` runs every part CI splits
//! the suite into, one after another; `--shuffle` runs the scenarios in an order a seed decides, to
//! prove that none depends on the ones before it; `--clips failed` cuts clips only of the
//! attempts that did not pass, for CI, which keeps a suite's evidence only when it fails. The full suite runs the panel web
//! scenarios against a fresh CI cluster instead (`cargo xtask cluster ci`, `cargo xtask deploy ci`),
//! with the worktree's organization and Realm host on top of the cluster's backend, plus the sign
//! in journey through the cluster's Authentik pages that no scenario can drive.
//!
//! `flutter drive` rather than `flutter test integration_test`: only the host driver
//! (`panel/test_driver/integration_test.dart`) can write files on desktop and on web, and it is
//! what receives the scenarios' results and screenshots.

pub(crate) mod failures;
mod game;
mod oldest_paper;
mod times;

use std::hash::{BuildHasher as _, Hasher as _, RandomState};
use std::io::Write;
use std::net::{Ipv4Addr, TcpListener};
use std::num::NonZeroU32;
use std::path::{Path, PathBuf};
use std::process::ExitStatus;
use std::time::Duration;

use anyhow::{Context as _, Result, bail};

use self::times::ScenarioTimes;
use crate::cluster::CiCluster;
use crate::deploy;
use crate::evidence::{self, Clips, Recorded, SCREEN, WindowMargins};
use crate::lock::{self, HeavyLock};
use crate::results::{self, AttemptPolicy, Outcome, Quarantine, TestRun};
use crate::skirout::base::harness::v1::test_run::Runner;
use crate::stack::spec::StackSpec;
use crate::stack::{self, typewriter};
use crate::{CommandExt, Context, cluster, generate, graph, process, secrets};

/// Where the stack writes the panel's compile time defines (it publishes the same path as
/// `STACK_PANEL_DEFINES`), relative to the repository root.
const PANEL_DEFINES: &str = ".xtask/state/stack/panel.json";

/// Where a suite keeps its stopped stack's logs and spans for failure folders, relative to the
/// repository root; outside the results folder, so CI never uploads them.
const STACK_EVIDENCE: &str = ".xtask/state/e2e";

/// Xcode build settings (Flutter passes `FLUTTER_XCODE_<setting>` variables to xcodebuild) that
/// sign the macOS app ad hoc without the keychain entitlement, so the build needs no provisioning
/// profile or developer account; scenarios keep tokens in memory. Linux ignores them.
const UNSIGNED_MACOS: [(&str, &str); 4] = [
    ("CODE_SIGN_IDENTITY", "-"),
    ("CODE_SIGN_STYLE", "Manual"),
    ("DEVELOPMENT_TEAM", ""),
    ("PROVISIONING_PROFILE_SPECIFIER", ""),
];

/// Relative to the repository root. Xcode applies command line settings to every target,
/// including the plugins' package targets, so the path passed is absolute.
const UNSIGNED_ENTITLEMENTS: &str = "panel/macos/Runner/EndToEnd.entitlements";

/// The devenv shell's Nix C toolchain. xcodebuild reads environment variables as build settings,
/// and these would replace Xcode's compiler and linker with the Nix wrappers, which cannot link a
/// macOS app.
const NIX_TOOLCHAIN: [&str; 3] = ["CC", "CXX", "LD"];

/// What `cargo xtask e2e` runs.
#[derive(clap::Args)]
pub struct E2eArgs {
    suite: Suite,
    /// Requirement ids (CONN-1) or full scenario ids; empty runs every scenario.
    #[arg(long, value_delimiter = ',')]
    pub(crate) only: Vec<String>,
    /// Attempts per selected scenario, instead of one attempt plus a rerun of failures.
    #[arg(long, default_value_t = NonZeroU32::MIN)]
    repeat: NonZeroU32,
    /// How many Minecraft clients the game suite's pool runs (3 by default); fewer fit a busy
    /// machine.
    #[arg(long)]
    pub(crate) clients: Option<NonZeroU32>,
    /// Which attempts of the panel suites get a clip and a preview cut from the recording; CI keeps
    /// a suite's evidence only when it fails, so it asks for `failed`. The game suites record none.
    #[arg(long, value_enum, default_value_t)]
    clips: Clips,
    /// The part of the suite to run when it is split over several runners, such as `2/3`; the
    /// whole suite (`1/1`) by default.
    #[arg(long, default_value_t = Shard::WHOLE)]
    shard: Shard,
    /// Runs the suite the way a ready pull request does: every shard CI gives a runner of its own,
    /// one after another, each on a fresh stack and with its own results folder.
    #[arg(long, conflicts_with_all = ["shard", "only", "record_times"])]
    as_ci: bool,
    /// Runs the panel scenarios in an order the seed decides instead of the order they register in.
    /// Without a seed it picks one and prints it; `--shuffle=<seed>` repeats that order. Which
    /// scenarios run stays the same, and a selection keeps the order the whole suite has.
    #[arg(long, value_name = "SEED", num_args = 0..=1, require_equals = true)]
    shuffle: Option<Option<u32>>,
    /// Writes each scenario's measured seconds to `panel/integration_test/scenario_times.toml`,
    /// which places the scenarios of a split suite in its shards; only a whole run of a panel
    /// suite records them.
    #[arg(long)]
    record_times: bool,
}

impl E2eArgs {
    /// One attempt and a rerun of failures, or exactly `--repeat` attempts.
    pub(crate) fn policy(&self) -> AttemptPolicy {
        match self.repeat.get() {
            1 => AttemptPolicy::RerunFailures(2),
            n => AttemptPolicy::Exactly(i32::try_from(n).unwrap_or(i32::MAX)),
        }
    }

    /// The part of the suite this run makes, refused for a suite that cannot split and beside
    /// `--only`, which names scenarios whatever shard holds them.
    pub(crate) fn shard(&self) -> Result<Shard> {
        if self.shard.is_whole() {
            return Ok(self.shard);
        }
        if !self.suite.splits() {
            bail!(
                "the {} suite runs whole; only the panel suites split into shards",
                self.suite.name()
            );
        }
        if !self.only.is_empty() {
            bail!("--only names scenarios of any shard, so it runs without --shard");
        }
        Ok(self.shard)
    }

    /// The parts of the suite this command runs, one after another: the one `--shard` names, or with
    /// `--as-ci` each one CI plans.
    fn parts(&self) -> Result<Vec<Shard>> {
        if !self.as_ci {
            return Ok(vec![self.shard()?]);
        }
        graph::ci_shards(self.suite).with_context(|| {
            format!(
                "no pull request runs the {} suite, so it has no CI split; run it without --as-ci",
                self.suite.name()
            )
        })
    }

    /// The seed that orders the scenarios, or `None` for the order they register in; refused for a
    /// suite whose cases Gradle orders.
    fn seed(&self) -> Result<Option<u32>> {
        let Some(asked) = self.shuffle else {
            return Ok(None);
        };
        if !self.suite.drives_scenarios() {
            bail!(
                "the {} suite runs no panel scenarios, which are what --shuffle orders",
                self.suite.name()
            );
        }
        Ok(Some(asked.unwrap_or_else(fresh_seed)))
    }

    /// Whether this run writes its scenarios' times ([`times`]).
    pub(crate) fn records_times(&self) -> Result<bool> {
        if self.record_times
            && (!self.suite.splits() || !self.shard.is_whole() || !self.only.is_empty())
        {
            bail!("--record-times records only a whole run of the panel or panel-web suite");
        }
        Ok(self.record_times)
    }
}

/// One of `count` parts of a suite, the `index`th counted from 1. Every registered case belongs
/// to exactly one part of a split, decided by the suite and its committed times alone (never by
/// `--only` or a rerun's selection), so the parts together run the whole suite and a rerun stays
/// inside its part.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Shard {
    index: NonZeroU32,
    count: NonZeroU32,
}

impl Shard {
    /// The whole suite on one runner.
    pub const WHOLE: Self = Self {
        index: NonZeroU32::MIN,
        count: NonZeroU32::MIN,
    };

    /// Every part of a split into `count`, in order.
    pub fn split(count: NonZeroU32) -> impl Iterator<Item = Self> {
        (1..=count.get())
            .filter_map(NonZeroU32::new)
            .map(move |index| Self { index, count })
    }

    pub fn is_whole(self) -> bool {
        self.count == NonZeroU32::MIN
    }

    pub fn index(self) -> NonZeroU32 {
        self.index
    }

    pub fn count(self) -> NonZeroU32 {
        self.count
    }

    /// What a run of this part of `suite` is called: its CI job, its results folder and the holder
    /// other runs wait for. A whole suite keeps its own name.
    pub fn name(self, suite: &str) -> String {
        if self.is_whole() {
            suite.to_owned()
        } else {
            format!("{suite}-{}-of-{}", self.index, self.count)
        }
    }
}

impl std::str::FromStr for Shard {
    type Err = anyhow::Error;

    fn from_str(text: &str) -> Result<Self> {
        let parsed = text.split_once('/').and_then(|(index, count)| {
            Some(Self {
                index: index.parse().ok()?,
                count: count.parse().ok()?,
            })
        });
        match parsed {
            Some(shard) if shard.index <= shard.count => Ok(shard),
            _ => bail!("a shard is <index>/<count> with 1 <= index <= count, such as 2/3"),
        }
    }
}

impl std::fmt::Display for Shard {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}/{}", self.index, self.count)
    }
}

/// An end to end suite: the device the panel runs on and the target it runs against.
#[derive(Clone, Copy, PartialEq, Eq, clap::ValueEnum)]
pub enum Suite {
    /// The panel as a desktop app on this machine, over native NATS.
    Panel,
    /// The panel in Chrome through chromedriver, over NATS websockets.
    PanelWeb,
    /// A fresh CI cluster with this commit's backend deployed, and the panel web scenarios
    /// against its real Authentik, operator mode NATS and runtime operator.
    Full,
    /// The product's game requirements (`gameTest` source sets outside `services/playtest`)
    /// against real Minecraft clients on a Paper in normal time, which the game pool boots on this
    /// machine inside the stack.
    Game,
    /// The framework's own game requirements (`gameTest` source sets in `services/playtest`), on
    /// the same pool without the stack.
    Playtest,
    /// Typewriter on the oldest Paper it supports, inside the stack and without a Minecraft client:
    /// its engine there checks the item codecs against that server's own. No pull request runs it.
    OldestPaper,
}

impl Suite {
    /// Its name on the command line, `cargo xtask e2e <name>`.
    pub fn name(self) -> &'static str {
        match self {
            Self::Panel => "panel",
            Self::PanelWeb => "panel-web",
            Self::Full => "full",
            Self::Game => "game",
            Self::Playtest => "playtest",
            Self::OldestPaper => "oldest-paper",
        }
    }

    /// Whether it splits into shards ([`Shard`]): the panel suites, whose scenario runner places
    /// each scenario in its shard. The game suites select their cases in Gradle and the full
    /// suite's sign in journey owns its requirement, so neither knows its part of a split yet.
    fn splits(self) -> bool {
        matches!(self, Self::Panel | Self::PanelWeb)
    }

    /// Whether it runs the panel's `integration_test` scenarios, whose runner orders them.
    fn drives_scenarios(self) -> bool {
        matches!(self, Self::Panel | Self::PanelWeb | Self::Full)
    }

    /// The whole run of one attempt once the stack is up: the app build, the scenarios and
    /// one rerun.
    fn budget(self) -> Duration {
        Duration::from_secs(30 * 60)
    }
}

/// Where the panel runs; names the suite's results folder.
#[derive(Clone, Copy)]
enum Device {
    Desktop,
    Chrome,
}

impl Device {
    fn name(self) -> &'static str {
        match self {
            Self::Desktop => "panel",
            Self::Chrome => "panel-web",
        }
    }

    /// The runner its scenarios report as.
    fn runner(self) -> Runner {
        match self {
            Self::Desktop => Runner::Panel,
            Self::Chrome => Runner::PanelWeb,
        }
    }
}

/// Runs the selected cases of the suite and reports them.
pub fn run(ctx: &Context, args: &E2eArgs) -> Result<()> {
    let parts = args.parts()?;
    // Refused before the suite runs, not once it has.
    args.records_times()?;
    let seed = args.seed()?;
    let suite = args.suite.name();
    if let Some(seed) = seed {
        println!("{suite}: shuffled with --shuffle={seed}, which repeats this order");
    }
    let ran = run_parts(suite, &parts, |shard| match args.suite {
        Suite::Panel => scenarios::<WorktreeStack>(ctx, args, shard, seed, Device::Desktop),
        Suite::PanelWeb => scenarios::<WorktreeStack>(ctx, args, shard, seed, Device::Chrome),
        Suite::Full => scenarios::<CiCluster>(ctx, args, shard, seed, Device::Chrome),
        Suite::Game => game::run(ctx, args, game::GameSuite::Game),
        Suite::Playtest => game::run(ctx, args, game::GameSuite::Playtest),
        Suite::OldestPaper => oldest_paper::run(ctx, args),
    });
    match seed {
        Some(seed) => ran.with_context(|| format!("{suite} ran shuffled with --shuffle={seed}")),
        None => ran,
    }
}

/// Runs each of `parts` of `suite` through `run`, those after a failed one too, as CI's runners do,
/// and fails naming the parts that failed.
fn run_parts(suite: &str, parts: &[Shard], mut run: impl FnMut(Shard) -> Result<()>) -> Result<()> {
    if let [only] = parts {
        return run(*only);
    }
    let mut failed = Vec::new();
    for part in parts {
        if process::interrupted() {
            bail!("interrupted");
        }
        let name = part.name(suite);
        println!("{name}: runs as its CI job does");
        if let Err(error) = run(*part) {
            eprintln!("{name}: {error:#}");
            failed.push(name);
        }
    }
    if !failed.is_empty() {
        bail!(
            "{} of {} parts failed: {}",
            failed.len(),
            parts.len(),
            failed.join(", ")
        );
    }
    Ok(())
}

/// A seed nobody chose, short enough to type again.
fn fresh_seed() -> u32 {
    let [a, b, c, d, ..] = RandomState::new().build_hasher().finish().to_le_bytes();
    u32::from_le_bytes([a, b, c, d]) % 1_000_000
}

/// What a suite runs against: brought up before the stack starts, the stack built on top of it,
/// and the drives every attempt makes there.
pub(crate) trait Target: Sized + 'static {
    /// Before the device's name in the results folder: `full-panel-web` on the CI cluster.
    const PREFIX: &'static str;
    /// What every attempt drives, in order. A drive runs on one target type, so a drive that
    /// needs the CI cluster is a type error in any other target's list.
    const DRIVES: &'static [Drive<Self>];
    /// Brings the target up before the stack starts.
    fn prepare(ctx: &Context) -> Result<Self>;
    /// The organization and Realm host on top of the target's backend.
    fn spec(&self) -> StackSpec;
    /// The port Chrome serves the panel on when the target accepts only one; any free port
    /// otherwise.
    fn web_port(&self) -> Option<u16>;
    /// Prints what explains a stack that could not run on the target, beyond the stack's own logs.
    fn report_stack_failure(&self, _ctx: &Context) {}
}

/// A fresh worktree stack, up for the run only; its own services bring its backend up.
pub(crate) struct WorktreeStack;

impl Target for WorktreeStack {
    const PREFIX: &'static str = "";
    const DRIVES: &'static [Drive<Self>] = &[Drive::SCENARIOS];

    fn prepare(_: &Context) -> Result<Self> {
        Ok(Self)
    }

    fn spec(&self) -> StackSpec {
        typewriter::panel()
    }

    fn web_port(&self) -> Option<u16> {
        None
    }
}

/// A fresh CI cluster with this commit's backend deployed.
impl Target for CiCluster {
    const PREFIX: &'static str = "full-";
    const DRIVES: &'static [Drive<Self>] = &[Drive::SCENARIOS, SIGN_IN];

    fn prepare(ctx: &Context) -> Result<Self> {
        let ci = cluster::create_ci(ctx, &secrets::Ci::load()?)?;
        deploy::deploy_ci(ctx, &ci)?;
        Ok(ci)
    }

    fn spec(&self) -> StackSpec {
        typewriter::ci_cluster_panel(self)
    }

    /// Its Authentik accepts the panel only at clients.json's panel origin.
    fn web_port(&self) -> Option<u16> {
        Some(self.panel_port())
    }

    /// The backend runs in the cluster, which is thrown away with the runner.
    fn report_stack_failure(&self, ctx: &Context) {
        self.print_failure(ctx);
    }
}

/// Takes the heavy lock at `lock`, then clears the previous run's results in `evidence`, all but
/// the entries named in `kept`, which outlive a run (the game's folders of earlier runs' logs).
/// Clearing only once the lock is held means a run that waits for its turn never removes the
/// results of the run still writing them.
fn take_turn(lock: &Path, holder: &str, evidence: &Path, kept: &[&str]) -> Result<HeavyLock> {
    let held = HeavyLock::acquire_at(lock, holder)?;
    if evidence.exists() {
        for entry in std::fs::read_dir(evidence)? {
            let path = entry?.path();
            if kept
                .iter()
                .any(|name| path.file_name() == Some(name.as_ref()))
            {
                continue;
            }
            let cleared = if path.is_dir() {
                std::fs::remove_dir_all(&path)
            } else {
                std::fs::remove_file(&path)
            };
            cleared.with_context(|| format!("cannot clear {}", path.display()))?;
        }
    }
    Ok(held)
}

/// Brings `T` up, then runs the selected cases of its drives' `shard` on `device`, in the order
/// `seed` decides, and reports them.
fn scenarios<T: Target>(
    ctx: &Context,
    args: &E2eArgs,
    shard: Shard,
    seed: Option<u32>,
    device: Device,
) -> Result<()> {
    let target = T::prepare(ctx)?;
    let name = shard.name(&format!("{}{}", T::PREFIX, device.name()));
    let shown = Path::new(evidence::RESULTS).join(&name);
    let evidence = ctx.root.join(&shown);
    let commit = ctx
        .tool(".", "git", &["rev-parse", "HEAD"])
        .output_text()?
        .trim()
        .to_owned();
    let quarantine = Quarantine::load(ctx)?;
    // Flutter builds the app inside `flutter drive`, so the whole run is one heavy build.
    let lock = || {
        take_turn(
            Path::new(lock::HEAVY_LOCK),
            &format!("e2e {name}"),
            &evidence,
            &[],
        )
    };
    let mut times = ScenarioTimes::load(&ctx.root)?;
    let defines = ctx.root.join(PANEL_DEFINES);
    let launch = Launch {
        ctx,
        device,
        defines: &defines,
        target: &target,
        shard,
        seed,
        seconds: times.of(args.suite)?,
    };
    let budget = args.suite.budget() * args.repeat.get();
    let keep = ctx.root.join(STACK_EVIDENCE).join(&name);
    // The panel compiles against the generated Skir and build_runner sources, which the stack
    // generates while it builds.
    let spec = target.spec().generating(&generate::PANEL_APP);
    let (mut run, stack) = stack::run_keeping_evidence(ctx, &spec, budget, &keep, |stack| {
        let mut lock = lock()?;
        let run = results::attempts(args.policy(), &args.only, &quarantine, |n, ids| {
            attempt::<T>(&evidence, n, ids, |drive, out, ids| {
                let recorded = (drive.launch)(&launch, ids)?
                    .in_dir("panel")
                    .env("EVIDENCE_DIR", out.display().to_string())
                    .log_to(out.join(failures::DRIVE_LOG))
                    .companions_log_to(out.join(BROWSER_LOG))
                    .reporting_as(device.runner())
                    .clipping(args.clips);
                // Without a results file the drive never ran (the build or the launch
                // failed), and recording fails.
                evidence::record_with(ctx, out, recorded, &mut *stack)
            })
        })?;
        // The rest of the turn went to building and starting the app and to the recording.
        lock.record_part("scenarios", scenario_time(&run));
        Ok(run)
    })
    .inspect_err(|_| {
        target.report_stack_failure(ctx);
        if let Err(error) = keep_stopped_run(&evidence, &commit) {
            eprintln!("xtask: the stopped run left no evidence: {error:#}");
        }
    })?;
    failures::collect(&evidence, &mut run, &stack)?;
    let run = TestRun { commit, ..run };
    let file = evidence.join("test_run.json");
    results::write(&run, &file)?;
    if args.record_times {
        times.record(args.suite, &run)?;
        times.write(&ctx.root)?;
        println!("{name}: recorded the scenarios' times in {}", times::TIMES);
    }
    verdict(
        &name,
        &file,
        &run,
        &quarantine,
        &shown,
        &mut std::io::stderr(),
    )?;
    println!(
        "{name}: {} scenarios passed ({})",
        run.cases.len(),
        file.display()
    );
    Ok(())
}

/// How long the scenarios of `run` themselves ran, every attempt included.
fn scenario_time(run: &TestRun) -> Duration {
    run.cases
        .iter()
        .flat_map(|case| &case.attempts)
        .map(|attempt| Duration::from_millis(u64::try_from(attempt.duration_millis).unwrap_or(0)))
        .sum()
}

/// Folds the drives' runs below `evidence`'s attempts into the suite's run, as a stopped suite has
/// no other: staging reads only that, so what finished and what was stopped reach the evidence.
fn keep_stopped_run(evidence: &Path, commit: &str) -> Result<()> {
    let mut suite: Option<TestRun> = None;
    for (path, mut run) in results::read_all(&evidence.join(results::ATTEMPTS))? {
        let folder = path
            .parent()
            .context("a run file without a folder")?
            .strip_prefix(evidence)?
            .display()
            .to_string();
        for attempt in run.cases.iter_mut().flat_map(|case| &mut case.attempts) {
            attempt.folder.clone_from(&folder);
        }
        let Some(suite) = &mut suite else {
            suite = Some(run);
            continue;
        };
        for case in run.cases {
            match suite.cases.iter_mut().find(|known| known.id == case.id) {
                Some(known) => known.attempts.extend(case.attempts),
                None => suite.cases.push(case),
            }
        }
    }
    let Some(suite) = suite else { return Ok(()) };
    let suite = TestRun {
        commit: commit.to_owned(),
        ..suite
    };
    results::write(&suite, &evidence.join("test_run.json"))
}

/// One `flutter drive` an attempt on a `T` makes: where its evidence lies inside
/// `attempts/<n>/`, the requirements it reports and the command it records.
pub(crate) struct Drive<T> {
    /// Below `attempts/<n>/`; `None` for the attempt folder itself.
    pub(crate) folder: Option<&'static str>,
    owns: Owns,
    /// The command for the drive's `ids` (every case when empty); it writes into the folder
    /// `EVIDENCE_DIR` names.
    launch: fn(&Launch<'_, T>, &[String]) -> Result<Recorded>,
}

/// The requirements a drive reports.
enum Owns {
    /// Every requirement no other drive of its target declares.
    Rest,
    /// Exactly these; every case the drive reports names one of them.
    Requirements(&'static [&'static str]),
}

/// The sign in journey, which names its requirement in
/// `panel/test_driver/sign_in_journey_test.dart`.
const SIGN_IN: Drive<CiCluster> = Drive {
    folder: Some("sign-in"),
    owns: Owns::Requirements(&["AUTH-2"]),
    launch: sign_in_journey,
};

/// What every drive's command is built from.
struct Launch<'a, T> {
    ctx: &'a Context,
    device: Device,
    defines: &'a Path,
    /// The target `T::prepare` brought up for this run.
    target: &'a T,
    /// The part of the suite the scenario drive runs.
    shard: Shard,
    /// What orders the scenarios, or `None` for the order they register in.
    seed: Option<u32>,
    /// The suite's measured scenario times ([`ScenarioTimes::of`]), which place each scenario in
    /// its shard.
    seconds: String,
}

impl<T: Target> Drive<T> {
    /// The panel's `integration_test` scenarios, which run on every target.
    const SCENARIOS: Self = Self {
        folder: None,
        owns: Owns::Rest,
        launch: scenario_drive::<T>,
    };

    /// Whether this drive, one of `T::DRIVES`, reports `requirement`.
    fn declares(&self, requirement: &str) -> bool {
        let owned = |drive: &Drive<T>| matches!(drive.owns, Owns::Requirements(owned) if owned.contains(&requirement));
        match self.owns {
            Owns::Requirements(_) => owned(self),
            Owns::Rest => !T::DRIVES.iter().any(owned),
        }
    }

    fn name(&self) -> &'static str {
        self.folder.unwrap_or("the scenario drive")
    }

    /// Attempt `n`'s evidence folder, relative to the suite's evidence folder.
    fn folder(&self, n: u32) -> PathBuf {
        let attempt = Path::new(results::ATTEMPTS).join(n.to_string());
        match self.folder {
            None => attempt,
            Some(below) => attempt.join(below),
        }
    }
}

/// The requirement an `--only` id names: the id itself, or the `[REQ]` prefix of a case id.
fn requirement_of(id: &str) -> &str {
    id.strip_prefix('[')
        .and_then(|rest| rest.split_once(']'))
        .map_or(id, |(requirement, _)| requirement)
}

/// The drives of `T` an attempt of `ids` launches, each with the ids it owns. Empty `ids` means
/// everything, so every drive runs with empty ids; otherwise a drive that owns none of them is
/// not launched.
fn route<T: Target>(ids: &[String]) -> Vec<(&'static Drive<T>, Vec<String>)> {
    T::DRIVES
        .iter()
        .filter_map(|drive| {
            let owned: Vec<String> = ids
                .iter()
                .filter(|id| drive.declares(requirement_of(id)))
                .cloned()
                .collect();
            (ids.is_empty() || !owned.is_empty()).then_some((drive, owned))
        })
        .collect()
}

/// Records one drive into `out` and returns its run (the drive's `test_run.json`) and exit.
pub(crate) type Record<'a, T> =
    dyn FnMut(&Drive<T>, &Path, &[String]) -> Result<(TestRun, ExitStatus)> + 'a;

/// Attempt `n` of `ids` (everything when empty) on `T`: every drive `route` hands ids runs
/// through `record` into its folder of `evidence`, and their cases fold into one run.
pub(crate) fn attempt<T: Target>(
    evidence: &Path,
    n: u32,
    ids: &[String],
    mut record: impl FnMut(&Drive<T>, &Path, &[String]) -> Result<(TestRun, ExitStatus)>,
) -> Result<TestRun> {
    let mut folded: Option<TestRun> = None;
    for (drive, owned) in route::<T>(ids) {
        let run = run_drive(drive, evidence, n, &owned, &mut record)?;
        match &mut folded {
            Some(folded) => folded.cases.extend(run.cases),
            None => folded = Some(run),
        }
    }
    folded.with_context(|| format!("no drive runs {}", ids.join(", ")))
}

/// Drives `drive`'s attempt `n` of `ids` into its folder of `evidence`: records it, reads its
/// run, records that folder on every attempt, and fails when the drive crashed ([`driven`]),
/// reported a requirement it does not declare, or, owning requirements, reported a case without
/// one.
fn run_drive<T: Target>(
    drive: &Drive<T>,
    evidence: &Path,
    n: u32,
    ids: &[String],
    record: &mut Record<'_, T>,
) -> Result<TestRun> {
    let folder = drive.folder(n);
    let (run, exit) = record(drive, &evidence.join(&folder), ids)?;
    let mut run = driven(exit, run)?;
    for case in &mut run.cases {
        match case.requirement.as_deref() {
            Some(requirement) if !drive.declares(requirement) => bail!(
                "{} reported {requirement}, which it does not declare",
                drive.name()
            ),
            None if matches!(drive.owns, Owns::Requirements(_)) => bail!(
                "{} reported {} without the requirement it proves",
                drive.name(),
                case.id
            ),
            _ => {}
        }
        for attempt in &mut case.attempts {
            attempt.folder = folder.display().to_string();
        }
    }
    Ok(run)
}

/// The panel's `integration_test` scenarios of the run's shard, `ids` limiting them to those
/// scenario or requirement ids (every scenario of the shard when empty). The scenario runner
/// decides which shard each scenario belongs to (`integration_test/support/scenario_selection.dart`). A
/// failing scenario is a result, not an error.
fn scenario_drive<T: Target>(launch: &Launch<'_, T>, ids: &[String]) -> Result<Recorded> {
    let mut command: Vec<String> = [
        "flutter",
        "drive",
        "--driver=test_driver/integration_test.dart",
        "--target=integration_test/all_test.dart",
    ]
    .map(String::from)
    .into();
    command.push(defines(launch.defines));
    if !ids.is_empty() {
        command.push(format!(
            "--dart-define=SCENARIOS={}",
            serde_json::to_string(ids)?
        ));
    }
    if !launch.shard.is_whole() {
        command.extend([
            format!("--dart-define=SHARD={}", launch.shard.index()),
            format!("--dart-define=SHARDS={}", launch.shard.count()),
            format!("--dart-define=SCENARIO_SECONDS={}", launch.seconds),
        ]);
    }
    if let Some(seed) = launch.seed {
        command.push(format!("--dart-define=SHUFFLE={seed}"));
    }
    match launch.device {
        Device::Desktop => {
            command.extend(["-d".into(), desktop_device()?.into()]);
            let recorded = UNSIGNED_MACOS.iter().fold(
                Recorded::video(command).env(
                    "FLUTTER_XCODE_CODE_SIGN_ENTITLEMENTS",
                    launch
                        .ctx
                        .root
                        .join(UNSIGNED_ENTITLEMENTS)
                        .display()
                        .to_string(),
                ),
                |recorded, (setting, value)| {
                    recorded.env(&format!("FLUTTER_XCODE_{setting}"), *value)
                },
            );
            Ok(NIX_TOOLCHAIN
                .iter()
                .fold(recorded, |recorded, key| recorded.env_remove(key)))
        }
        Device::Chrome => in_chrome(command, launch),
    }
}

/// `flutter drive` `command` in Chrome through chromedriver, serving the panel on the target's
/// web port when it accepts only one.
fn in_chrome<T: Target>(mut command: Vec<String>, launch: &Launch<'_, T>) -> Result<Recorded> {
    // A free port rather than chromedriver's 4444, so worktrees can run this at once.
    let port = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))?
        .local_addr()?
        .port();
    command.extend([
        "-d".into(),
        "web-server".into(),
        "--browser-name=chrome".into(),
        format!("--driver-port={port}"),
        // Linux records Chrome's window on the virtual display; elsewhere nothing is
        // recorded and no window should open.
        if cfg!(target_os = "linux") {
            "--no-headless".into()
        } else {
            "--headless".into()
        },
        // Without a GPU (a CI runner), WebGL2, which the panel's Rive animations need, comes
        // only from SwiftShader, and Chrome no longer falls back to it on its own.
        "--web-browser-flag=--enable-unsafe-swiftshader".into(),
    ]);
    // A permission prompt would cover the panel and wait for a click nothing gives.
    command.push("--web-browser-flag=--deny-permission-prompts".into());
    // Every machine runs the scenarios at the recorded size, since a layout can break at only
    // one size. A wrong margin stops the run with the page's real size.
    let (right, top) = if cfg!(target_os = "linux") {
        (CHROME_MARGINS.right, CHROME_MARGINS.top)
    } else {
        // Headless Chrome on macOS still takes its toolbar's height off the page.
        (0, 143)
    };
    command.extend([
        format!(
            "--browser-dimension={}x{}",
            SCREEN.0 + right,
            SCREEN.1 + top
        ),
        // Chrome on the runner otherwise scales the page by 1.05, past the display's edge.
        "--web-browser-flag=--force-device-scale-factor=1".into(),
        format!("--dart-define=RECORDED_VIEWPORT={}x{}", SCREEN.0, SCREEN.1),
    ]);
    // chromedriver drives only the Chrome release it was built for. Without a binary it starts
    // whatever Chrome the machine has, such as a CI runner's preinstalled one, so the devenv
    // Chrome it matches is named where devenv provides one.
    if let Some(chrome) = std::env::var_os("CHROME_EXECUTABLE") {
        command.push(format!("--chrome-binary={}", chrome.to_string_lossy()));
    }
    if let Some(web_port) = launch.target.web_port() {
        command.push(format!("--web-port={web_port}"));
    }
    Ok(Recorded::video(command)
        .with_margins(CHROME_MARGINS)
        // Chrome's log holds the page's console, which `flutter drive` does not forward on the
        // web, so a stopped run still knows where its scenarios were.
        .with(vec![
            "chromedriver".into(),
            format!("--port={port}"),
            "--enable-chrome-logs".into(),
        ]))
}

/// Where a drive's companions log, beside its output: the browser and its driver.
const BROWSER_LOG: &str = "browser.log";

/// What Chrome draws beside the page: its tabs, toolbar and automation banner. `flutter drive`
/// always resizes the window, which ends kiosk and fullscreen modes, and the banner stays in both.
/// A scenario fails when the page is not the recorded size (`Panel.launch`).
const CHROME_MARGINS: WindowMargins = WindowMargins { right: 1, top: 144 };

/// The fixture user the sign in journey signs in as.
const JOURNEY_USER: &str = "ada";

/// The sign in journey through the CI cluster's Authentik pages, which no scenario can drive
/// (`panel/test_driver/sign_in_journey_test.dart`), signing in as [`JOURNEY_USER`] with the
/// password of its sign in form. It runs its one case whatever ids it is handed.
fn sign_in_journey(launch: &Launch<'_, CiCluster>, _ids: &[String]) -> Result<Recorded> {
    let password = launch
        .target
        .test_user_passwords(launch.ctx)?
        .remove(&format!("{JOURNEY_USER}.password"))
        .with_context(|| format!("the CI cluster has no sign in password for {JOURNEY_USER}"))?;
    let command = [
        "flutter",
        "drive",
        "--driver=test_driver/sign_in_journey_test.dart",
        "--target=test_driver/sign_in_journey.dart",
    ]
    .map(String::from)
    .into_iter()
    .chain([defines(launch.defines)])
    .collect();
    Ok(in_chrome(command, launch)?
        .env("STACK_SIGN_IN_USERNAME", JOURNEY_USER)
        .env("STACK_SIGN_IN_PASSWORD", password))
}

/// The results of one drive that exited with `exit`. A drive that exits non zero without a
/// failing scenario crashed (the build, the launch or the driver failed), so its results prove
/// nothing; a failing scenario explains the exit and is a result.
fn driven(exit: ExitStatus, run: TestRun) -> Result<TestRun> {
    let failed = run
        .cases
        .iter()
        .flat_map(|case| &case.attempts)
        .any(|attempt| matches!(attempt.outcome, Outcome::Failed(_)));
    if !exit.success() && !failed {
        bail!(
            "flutter drive failed with {exit} without a failing scenario; its output above says why"
        );
    }
    Ok(run)
}

/// The suite's verdict on its `run`, written to `file` in the `evidence` folder: every case that
/// did not plainly pass goes to `out`, pointing at its evidence, and the run fails when a
/// scenario failed or none was reported.
fn verdict(
    name: &str,
    file: &Path,
    run: &TestRun,
    quarantine: &Quarantine,
    evidence: &Path,
    out: &mut dyn Write,
) -> Result<()> {
    // Every suite drives the same registered scenarios, so a drive reporting none is broken.
    if run.cases.is_empty() {
        bail!(
            "{name}: the drive reported no scenarios ({})",
            file.display()
        );
    }
    results::report(run, quarantine, Some(evidence), out)
}

fn defines(file: &Path) -> String {
    format!("--dart-define-from-file={}", file.display())
}

/// The Flutter desktop device of this machine.
fn desktop_device() -> Result<&'static str> {
    if cfg!(target_os = "macos") {
        Ok("macos")
    } else if cfg!(target_os = "linux") {
        Ok("linux")
    } else {
        bail!("the panel suite runs on macOS and Linux")
    }
}

#[cfg(test)]
mod tests {
    use clap::ValueEnum as _;

    use super::*;
    use crate::test_support::{
        Drove, drive_attempts, drove, e2e_args as parsed, exited, failed, refusal, report_text,
        requirement_run, run,
    };

    #[test]
    fn each_suite_s_name_is_the_one_its_command_line_takes() {
        for suite in Suite::value_variants() {
            assert!(
                Suite::from_str(suite.name(), false).is_ok_and(|parsed| parsed == *suite),
                "{}",
                suite.name()
            );
        }
    }

    #[test]
    fn a_stopped_suite_keeps_what_every_drive_left() {
        let evidence = tempfile::tempdir().unwrap();
        let attempts = evidence.path().join(results::ATTEMPTS);
        results::write(
            &requirement_run("CONN-1", "[CONN-1] Reconnects", Outcome::Passed),
            &attempts.join("1").join("test_run.json"),
        )
        .unwrap();
        results::write(
            &requirement_run("CONN-1", "[CONN-1] Reconnects", Outcome::Passed),
            &attempts.join("2").join("test_run.json"),
        )
        .unwrap();
        results::write(
            &run(&[(
                "the drive was stopped before it reported",
                failed("out of time"),
            )]),
            &attempts.join("2").join("sign-in").join("test_run.json"),
        )
        .unwrap();

        keep_stopped_run(evidence.path(), "abc").unwrap();

        let suite = results::read(&evidence.path().join("test_run.json")).unwrap();
        assert_eq!(suite.commit, "abc");
        let folders = |id: &str| -> Vec<String> {
            let case = suite.cases.iter().find(|case| case.id == id).unwrap();
            case.attempts.iter().map(|a| a.folder.clone()).collect()
        };
        assert_eq!(folders("[CONN-1] Reconnects"), ["attempts/1", "attempts/2"]);
        assert_eq!(
            folders("the drive was stopped before it reported"),
            ["attempts/2/sign-in"]
        );
    }

    #[test]
    fn a_suite_stopped_before_any_drive_keeps_nothing() {
        let evidence = tempfile::tempdir().unwrap();

        keep_stopped_run(evidence.path(), "abc").unwrap();

        assert!(!evidence.path().join("test_run.json").exists());
    }

    #[test]
    fn each_attempt_launches_the_drives_of_its_target_that_own_the_selection() {
        let reply = |folder: Option<&str>, _| match folder {
            None => requirement_run("CONN-1", "[CONN-1] Reconnects", Outcome::Passed),
            Some(_) => requirement_run("AUTH-2", "[AUTH-2] Signs in", Outcome::Passed),
        };
        let ci = |args: &[&str]| {
            drive_attempts::<CiCluster>(&parsed(args).unwrap(), reply)
                .unwrap()
                .1
        };
        let worktree = |args: &[&str]| {
            drive_attempts::<WorktreeStack>(&parsed(args).unwrap(), reply)
                .unwrap()
                .1
        };
        let table: [(Drove, Drove); 4] = [
            (
                ci(&["full"]),
                drove(&[("attempts/1", &[]), ("attempts/1/sign-in", &[])]),
            ),
            (worktree(&["panel-web"]), drove(&[("attempts/1", &[])])),
            (
                ci(&["full", "--only", "CONN-1"]),
                drove(&[("attempts/1", &["CONN-1"])]),
            ),
            (
                ci(&["full", "--only", "CONN-1,AUTH-2", "--repeat", "2"]),
                drove(&[
                    ("attempts/1", &["CONN-1"]),
                    ("attempts/1/sign-in", &["AUTH-2"]),
                    ("attempts/2", &["CONN-1"]),
                    ("attempts/2/sign-in", &["AUTH-2"]),
                ]),
            ),
        ];
        for (made, expected) in table {
            assert_eq!(made, expected);
        }
    }

    #[test]
    fn a_requirement_drive_reporting_a_case_without_a_requirement_fails_the_run() {
        let args = parsed(&["full", "--only", "AUTH-2"]).unwrap();
        let error =
            drive_attempts::<CiCluster>(&args, |_, _| run(&[("Signs in", Outcome::Passed)]))
                .unwrap_err();
        assert_eq!(
            error.to_string(),
            "sign-in reported Signs in without the requirement it proves"
        );
    }

    #[test]
    fn a_waiting_run_keeps_the_running_run_s_results_until_its_turn() {
        let dir = tempfile::tempdir().unwrap();
        let (lock, evidence) = (dir.path().join("heavy.lock"), dir.path().join("panel"));
        std::fs::create_dir(&evidence).unwrap();
        std::fs::write(evidence.join("test_run.json"), "{}").unwrap();
        let running = HeavyLock::acquire_at(&lock, "first run").unwrap();
        let waiting = std::thread::spawn({
            let (lock, evidence) = (lock.clone(), evidence.clone());
            move || take_turn(&lock, "second run", &evidence, &[]).map(drop)
        });
        std::thread::sleep(std::time::Duration::from_millis(300));
        assert!(
            evidence.join("test_run.json").exists(),
            "a waiting run must not clear the running run's results"
        );
        drop(running);
        waiting.join().unwrap().unwrap();
        assert!(
            !evidence.join("test_run.json").exists(),
            "its turn starts by clearing the previous results"
        );
    }

    #[test]
    fn a_repeated_journey_selection_drives_only_the_journey_into_its_own_folder() {
        let args = parsed(&["full", "--only", "AUTH-2", "--repeat", "5"]).unwrap();
        let (folded, drove) = drive_attempts::<CiCluster>(&args, |_, _| {
            requirement_run("AUTH-2", "[AUTH-2] Signs in", Outcome::Passed)
        })
        .unwrap();
        let folders: Vec<String> = (1..=5).map(|n| format!("attempts/{n}/sign-in")).collect();
        assert_eq!(
            drove,
            folders
                .iter()
                .map(|folder| (folder.clone(), vec!["AUTH-2".to_owned()]))
                .collect::<Vec<_>>()
        );
        let recorded: Vec<&str> = folded.cases[0]
            .attempts
            .iter()
            .map(|attempt| attempt.folder.as_str())
            .collect();
        assert_eq!(recorded, folders);
    }

    #[test]
    fn a_rerun_after_a_failed_journey_drives_only_the_journey() {
        let args = parsed(&["full", "--only", "CONN-1,AUTH-2"]).unwrap();
        let (_, made) = drive_attempts::<CiCluster>(&args, |folder, n| match (folder, n) {
            (None, _) => requirement_run("CONN-1", "[CONN-1] Reconnects", Outcome::Passed),
            (_, 1) => requirement_run("AUTH-2", "[AUTH-2] Signs in", failed("boom")),
            _ => requirement_run("AUTH-2", "[AUTH-2] Signs in", Outcome::Passed),
        })
        .unwrap();
        assert_eq!(
            made,
            drove(&[
                ("attempts/1", &["CONN-1"]),
                ("attempts/1/sign-in", &["AUTH-2"]),
                ("attempts/2/sign-in", &["[AUTH-2] Signs in"]),
            ])
        );
    }

    #[test]
    fn a_drive_reporting_a_requirement_it_does_not_declare_fails_the_run() {
        let args = parsed(&["full", "--only", "AUTH-2"]).unwrap();
        let error = drive_attempts::<CiCluster>(&args, |_, _| {
            requirement_run("AUTH-3", "[AUTH-3] Signs up", Outcome::Passed)
        })
        .unwrap_err();
        assert_eq!(
            error.to_string(),
            "sign-in reported AUTH-3, which it does not declare"
        );
    }

    #[test]
    fn the_report_points_a_failed_attempt_at_the_folder_its_drive_wrote() {
        let mut journey = requirement_run("AUTH-2", "[AUTH-2] Signs in", failed("boom"));
        journey.cases[0].attempts[0].folder = "attempts/1/sign-in".to_owned();
        let (result, out) = report_text(&journey, &Quarantine::default());
        assert!(result.is_err());
        assert_eq!(
            out,
            "[AUTH-2] Signs in: failed 1 of 1 attempts (1); see results/panel/attempts/1/sign-in/\n"
        );
    }

    #[test]
    fn a_shard_names_one_part_of_a_count_and_nothing_else() {
        let shard = |text: &str| text.parse::<Shard>().map(|shard| shard.to_string());
        assert_eq!(shard("1/2").unwrap(), "1/2");
        assert_eq!(shard("2/2").unwrap(), "2/2");
        for refused in ["0/2", "3/2", "1/0", "2", "a/b", "1/2/3", ""] {
            assert!(shard(refused).is_err(), "{refused}");
        }
    }

    #[test]
    fn a_suite_runs_whole_unless_a_shard_is_named() {
        assert_eq!(
            parsed(&["panel-web"]).unwrap().shard().unwrap(),
            Shard::WHOLE
        );
    }

    /// A shard holds only some scenarios, so an id of another shard would match nothing and read
    /// as an id no scenario has.
    #[test]
    fn named_scenarios_run_whatever_shard_they_are_in() {
        let error = parsed(&["panel-web", "--only", "CONN-1", "--shard", "1/2"])
            .unwrap()
            .shard()
            .unwrap_err()
            .to_string();
        assert_eq!(
            error,
            "--only names scenarios of any shard, so it runs without --shard"
        );
        assert!(
            parsed(&["panel-web", "--only", "CONN-1", "--shard", "1/1"])
                .unwrap()
                .shard()
                .is_ok()
        );
    }

    /// The game suites select their cases in Gradle and the full suite's sign in journey owns its
    /// requirement, so neither knows which part of a split it would run yet.
    #[test]
    fn only_the_panel_suites_split_into_shards() {
        for suite in ["panel", "panel-web"] {
            assert!(parsed(&[suite, "--shard", "1/2"]).unwrap().shard().is_ok());
        }
        for suite in ["full", "game", "playtest"] {
            assert!(parsed(&[suite, "--shard", "1/1"]).unwrap().shard().is_ok());
            let error = parsed(&[suite, "--shard", "1/2"])
                .unwrap()
                .shard()
                .unwrap_err()
                .to_string();
            assert_eq!(
                error,
                format!("the {suite} suite runs whole; only the panel suites split into shards")
            );
        }
    }

    /// The scenario runner splits and orders the suite itself, so a shuffled shard's drive hands it
    /// the shard, the measured times and the seed; a plain whole run passes none of them.
    #[test]
    fn a_shard_s_drive_hands_the_scenario_runner_its_part_the_suite_s_times_and_its_seed() {
        let ctx = Context {
            root: PathBuf::from("/repo"),
            shared: None,
            sources: None,
            launcher: &[],
        };
        let seconds = r#"{"[CONN-1.E1] resumes":112}"#.to_owned();
        let defines = |shard: &str, seed: Option<u32>| {
            let launch = Launch {
                ctx: &ctx,
                device: Device::Chrome,
                defines: Path::new("/repo/panel.json"),
                target: &WorktreeStack,
                shard: shard.parse().unwrap(),
                seed,
                seconds: seconds.clone(),
            };
            scenario_drive(&launch, &[])
                .unwrap()
                .command
                .into_iter()
                .filter(|argument| {
                    ["SHARD", "SCENARIO_SECONDS", "SHUFFLE"]
                        .iter()
                        .any(|define| argument.starts_with(&format!("--dart-define={define}")))
                })
                .collect::<Vec<_>>()
        };
        assert_eq!(
            defines("2/2", Some(7)),
            [
                "--dart-define=SHARD=2",
                "--dart-define=SHARDS=2",
                r#"--dart-define=SCENARIO_SECONDS={"[CONN-1.E1] resumes":112}"#,
                "--dart-define=SHUFFLE=7",
            ]
        );
        assert!(defines("1/1", None).is_empty());
    }

    #[test]
    fn a_run_as_ci_makes_every_part_ci_plans_and_nothing_else() {
        let parts = |args: &[&str]| -> Vec<String> {
            let parts = parsed(args).unwrap().parts().unwrap();
            parts.iter().map(Shard::to_string).collect()
        };
        assert_eq!(parts(&["panel-web", "--as-ci"]), ["1/2", "2/2"]);
        assert_eq!(parts(&["game", "--as-ci"]), ["1/1"]);
        assert_eq!(parts(&["panel-web"]), ["1/1"]);
        assert_eq!(
            refusal(parsed(&["panel", "--as-ci"]).unwrap().parts()),
            "no pull request runs the panel suite, so it has no CI split; run it without --as-ci"
        );
        for beside in [
            &["--shard", "1/2"][..],
            &["--only", "CONN-1"],
            &["--record-times"],
        ] {
            let args = [&["panel-web", "--as-ci"], beside].concat();
            assert!(parsed(&args).is_err(), "{beside:?}");
        }
    }

    #[test]
    fn a_failed_part_does_not_keep_the_next_from_running() {
        let parts: Vec<Shard> = Shard::split(NonZeroU32::new(3).unwrap()).collect();
        let mut ran = Vec::new();
        let error = refusal(run_parts("panel-web", &parts, |part| {
            ran.push(part);
            if part.index().get() == 2 {
                bail!("boom");
            }
            Ok(())
        }));
        assert_eq!(ran, parts);
        assert_eq!(error, "1 of 3 parts failed: panel-web-2-of-3");
    }

    #[test]
    fn a_shuffle_keeps_the_seed_it_is_given_and_picks_one_otherwise() {
        let seed = |args: &[&str]| parsed(args).unwrap().seed();
        assert_eq!(seed(&["panel-web"]).unwrap(), None);
        assert_eq!(seed(&["panel-web", "--shuffle=7"]).unwrap(), Some(7));
        assert!(seed(&["panel", "--shuffle"]).unwrap().is_some());
        assert_eq!(
            refusal(seed(&["game", "--shuffle"])),
            "the game suite runs no panel scenarios, which are what --shuffle orders"
        );
    }

    /// A whole run reports every scenario the suite registers, so its times replace the suite's
    /// and drop those of removed scenarios; part of a suite would drop the rest.
    #[test]
    fn only_a_whole_run_of_a_panel_suite_records_its_times() {
        for suite in ["panel", "panel-web"] {
            assert!(
                parsed(&[suite, "--record-times"])
                    .unwrap()
                    .records_times()
                    .unwrap()
            );
            assert!(!parsed(&[suite]).unwrap().records_times().unwrap());
        }
        for refused in [
            &["panel-web", "--record-times", "--shard", "1/2"][..],
            &["panel-web", "--record-times", "--only", "CONN-1"],
            &["full", "--record-times"],
            &["game", "--record-times"],
        ] {
            let error = refusal(parsed(refused).unwrap().records_times());
            assert_eq!(
                error, "--record-times records only a whole run of the panel or panel-web suite",
                "{refused:?}"
            );
        }
    }

    #[test]
    fn a_repeat_of_zero_is_refused() {
        assert!(parsed(&["panel", "--repeat", "0"]).is_err());
    }

    #[test]
    fn a_drive_that_crashes_without_results_fails_the_run_and_says_so() {
        let error = driven(exited(1), run(&[])).unwrap_err().to_string();
        assert!(error.contains("without a failing scenario"), "{error}");
    }

    #[test]
    fn a_drive_that_crashes_after_passing_scenarios_fails_the_run() {
        assert!(driven(exited(1), run(&[("a", Outcome::Passed)])).is_err());
    }

    #[test]
    fn a_drive_that_exits_non_zero_for_a_failing_scenario_reports_it() {
        let reported = driven(exited(1), run(&[("a", failed("boom"))])).unwrap();
        assert!(matches!(
            reported.cases[0].attempts[0].outcome,
            Outcome::Failed(_)
        ));
    }

    #[test]
    fn a_run_that_reports_no_scenarios_fails() {
        let error = refusal(verdict(
            "panel",
            Path::new("test_run.json"),
            &run(&[]),
            &Quarantine::default(),
            Path::new("results/panel"),
            &mut Vec::new(),
        ));
        assert!(error.contains("no scenarios"), "{error}");
    }

    #[test]
    fn a_run_whose_scenarios_pass_passes() {
        let passing = run(&[("a", Outcome::Passed), ("b", Outcome::Passed)]);
        assert!(driven(exited(0), passing.clone()).is_ok());
        assert!(
            verdict(
                "panel",
                Path::new("test_run.json"),
                &passing,
                &Quarantine::default(),
                Path::new("results/panel"),
                &mut Vec::new()
            )
            .is_ok()
        );
    }

    #[test]
    fn a_run_with_one_failing_scenario_fails_and_names_it() {
        let failing = run(&[("a", Outcome::Passed), ("b", failed("boom"))]);
        let error = refusal(verdict(
            "panel",
            Path::new("test_run.json"),
            &failing,
            &Quarantine::default(),
            Path::new("results/panel"),
            &mut Vec::new(),
        ));
        assert!(error.contains("1 of 2 cases failed: b"), "{error}");
    }
}
