//! `cargo xtask ready`: is this change ready to hand in? It fixes the style, brings in the newest base,
//! compiles, runs the new and edited tests, what failed here before and the short list, and answers
//! with one verdict. A group that passed with the same files is not run again, so asking twice is
//! cheap. GitHub asks only the quick part of a pull request, and after the merge every part, on clean
//! machines and with the key journeys.

mod newest;
mod style;

use std::collections::BTreeSet;
use std::fs::{self, File};
use std::os::unix::process::CommandExt as _;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Instant;

use anyhow::{Context as _, Result, bail};
use clap::{Args, ValueEnum};

use crate::e2e::{self, E2eArgs, Suite};
use crate::graph::{self, Area, Failed, Reuse, Step};
use crate::results::Quarantine;
use crate::review::change::{Change, Status};
use crate::short_list::Part;
use crate::short_list::decide;
use crate::short_list::file::ShortList;
use crate::short_list::rules::TestRules;
use crate::unit_tests::{self, Cases, Request};
use crate::{Context, gradle, open_failures, spare};

#[derive(Args)]
pub struct ReadyArgs {
    /// Only this part of the change instead of every part it affects.
    #[arg(long, value_enum)]
    part: Option<Share>,
    /// Checks the checkout as it is, without fixing its style or merging anything into it.
    #[arg(long)]
    on_github: bool,
    /// Runs every group, also one that already passed on this machine with the same files.
    #[arg(long)]
    rerun: bool,
}

/// A share of a change that one GitHub job proves.
#[derive(Clone, Copy, Debug, PartialEq, Eq, ValueEnum)]
pub enum Share {
    Kotlin,
    Panel,
    Rust,
    Components,
    /// What takes seconds: the project rules, the protocol, the manifests, the site and the harness.
    Fast,
    JourneysBrowser,
    JourneysGame,
}

impl Share {
    fn areas(self) -> &'static [Area] {
        match self {
            Self::Kotlin => &[Area::Services],
            Self::Panel => &[Area::Panel, Area::PanelApp],
            Self::Rust => &[Area::Backend],
            Self::Components => &[Area::Components],
            Self::Fast => &[
                Area::Protocol,
                Area::Gitops,
                Area::Docs,
                Area::Quality,
                Area::Xtask,
            ],
            Self::JourneysBrowser | Self::JourneysGame => &[],
        }
    }

    /// The parts whose code its journeys go through.
    fn travels(self) -> &'static [Self] {
        match self {
            Self::JourneysBrowser => &[Self::Kotlin, Self::Panel, Self::Rust],
            Self::JourneysGame => &[Self::Kotlin, Self::Rust],
            _ => &[],
        }
    }

    /// The shares a change to `paths` affects.
    fn affected(paths: &[PathBuf]) -> Vec<Self> {
        let touched = |share: &Self| {
            !graph::affected(graph::before(share.areas()), paths).is_empty()
                && !share.areas().is_empty()
        };
        Self::value_variants()
            .iter()
            .copied()
            .filter(|share| touched(share) || share.travels().iter().any(touched))
            .collect()
    }
}

pub fn run(ctx: &Context, args: &ReadyArgs) -> Result<()> {
    let started = Instant::now();
    if !args.on_github {
        spare::tell_news(ctx)?;
        style::fix(ctx, &changed_paths(ctx)?)?;
        match newest::merge(ctx)? {
            newest::Newest::In => {}
            // Its result would count for the new checks, which this program does not know.
            newest::Newest::AnotherHarness => return Err(start_again(ctx)),
            newest::Newest::Conflicts(files) => bail!(
                "NOT READY. The newest {} does not merge cleanly. Fix this first:\n  \
                 git merge {}\n  conflicts in {}",
                newest::BASE,
                newest::BASE,
                files.join(", ")
            ),
        }
    }
    if let Some(share @ (Share::JourneysBrowser | Share::JourneysGame)) = args.part {
        return journeys(ctx, share, &changed_paths(ctx)?);
    }
    let (steps, failed) = graph::run_until_current(
        ctx,
        &|| steps_of(ctx, args.part),
        Reuse { rerun: args.rerun },
    )?;
    if steps.is_empty() {
        println!("READY. The change touches nothing a check reads.");
        return Ok(());
    }
    if failed.is_empty() && !args.on_github {
        // Only a favour: the change is ready whether or not the rest runs too.
        if let Err(error) = spare::leave(ctx) {
            eprintln!("the rest of the tests will not run in spare time: {error:#}");
        }
    }
    verdict(&steps, &failed, started.elapsed().as_secs())
}

/// Replaces this program with the one the files now build. Returns only when that cannot start.
fn start_again(ctx: &Context) -> anyhow::Error {
    println!("the harness changed with it, so this starts again with the new one");
    let error = Command::new("cargo")
        .arg("xtask")
        .args(std::env::args_os().skip(1))
        .current_dir(&ctx.root)
        .exec();
    anyhow::Error::new(error).context("cannot start the new harness; run this again")
}

/// The steps the change needs as it is now, or those of `part`.
fn steps_of(ctx: &Context, part: Option<Share>) -> Result<Vec<&'static Step>> {
    let paths = changed_paths(ctx)?;
    let shares = match part {
        Some(part) => vec![part],
        // The journeys build and start a whole stack, so only GitHub runs them, after the merge.
        None => Share::affected(&paths)
            .into_iter()
            .filter(|share| share.travels().is_empty())
            .collect(),
    };
    let areas: Vec<Area> = shares
        .iter()
        .flat_map(|share| share.areas())
        .copied()
        .collect();
    // No area at all would name every one.
    if areas.is_empty() {
        return Ok(Vec::new());
    }
    worth_running(
        ctx,
        graph::affected(graph::before(&areas), &paths),
        part.is_some(),
        graph::before(&areas),
    )
}

/// The steps of a named part, or else the affected ones, without those that would wait for a turn only
/// to find that they have no test to run.
fn worth_running(
    ctx: &Context,
    affected: Vec<&'static Step>,
    named: bool,
    all: Vec<&'static Step>,
) -> Result<Vec<&'static Step>> {
    let mut steps = if named { all } else { affected };
    for part in Part::ALL {
        let selection = Selection::of(ctx, part)?;
        for (units, name) in [
            (&selection.edited, edited_step(part)),
            (&selection.listed, listed_step(part)),
        ] {
            if units.is_empty() {
                steps.retain(|step| step.name != name);
            }
        }
    }
    Ok(steps)
}

fn verdict(steps: &[&Step], failed: &[Failed], seconds: u64) -> Result<()> {
    let took = format!("{} min {} s", seconds / 60, seconds % 60);
    let Some(first) = failed.first() else {
        println!(
            "READY. {} groups passed with these files, {took}.",
            steps.len()
        );
        return Ok(());
    };
    let mut text = format!("NOT READY. Fix this first: {}\n  {}", first.step, first.why);
    if let Some(log) = &first.log {
        text.push_str(&format!("\n  full log: {}", log.display()));
    }
    let rest: Vec<&str> = failed[1..].iter().map(|it| it.step).collect();
    if !rest.is_empty() {
        text.push_str(&format!("\nAfter that: {}", rest.join(", ")));
    }
    bail!("{text}")
}

fn changed_paths(ctx: &Context) -> Result<Vec<PathBuf>> {
    crate::review::changed_paths(ctx, None)
}

/// The units a change runs before a merge.
#[derive(Debug, Default, PartialEq, Eq)]
struct Selection {
    /// New and edited ones, and those that failed in this worktree and have not passed since.
    edited: BTreeSet<String>,
    /// Those of the short list the change did not edit. One that failed here before is in both: which
    /// tests failed here is no part of what a result is kept for, and another worktree may take it over.
    listed: BTreeSet<String>,
}

impl Selection {
    fn of(ctx: &Context, part: Part) -> Result<Self> {
        Self::since(ctx, part, None)
    }

    fn since(ctx: &Context, part: Part, base: Option<&str>) -> Result<Self> {
        let mut edited = edited_units(ctx, part, base)?;
        let mut listed = listed(ctx, part)?;
        listed.retain(|unit| !edited.contains(unit));
        edited.extend(open_failures::units(ctx, part)?);
        Ok(Self { edited, listed })
    }
}

/// The units of `part` in the files the change since `base` adds or edits.
fn edited_units(ctx: &Context, part: Part, base: Option<&str>) -> Result<BTreeSet<String>> {
    let mut edited = BTreeSet::new();
    for file in Change::load(ctx, base)?
        .files
        .iter()
        .filter(|it| it.status != Status::Deleted)
    {
        edited.extend(units_in(ctx, part, &file.path)?);
    }
    Ok(edited)
}

/// Every unit of `part` that `ready` runs for the change since `base`.
pub fn selected(ctx: &Context, part: Part, base: &str) -> Result<BTreeSet<String>> {
    let Selection { edited, listed } = Selection::since(ctx, part, Some(base))?;
    Ok(edited.into_iter().chain(listed).collect())
}

/// How a suite is called that only the night's `scale` part runs. Its module leaves it out of `test`.
const MEASUREMENT: &str = "Measurement";

/// The units the file `path` declares, none when it is no test file of `part`.
pub fn units_in(ctx: &Context, part: Part, path: &Path) -> Result<Vec<String>> {
    let Some(file) = path.to_str() else {
        return Ok(Vec::new());
    };
    match part {
        Part::Kotlin => {
            let Some(folder) = gradle::tested_folder(file) else {
                return Ok(Vec::new());
            };
            let suites = gradle::declared_suites(ctx, file)?;
            if suites.is_empty() {
                return Ok(Vec::new());
            }
            let project = gradle::Projects::load(ctx)?.at(folder)?;
            Ok(suites
                .into_iter()
                .filter(|suite| !suite.ends_with(MEASUREMENT))
                .map(|suite| format!("{project} {suite}"))
                .collect())
        }
        Part::Panel => Ok(unit_tests::package_of(file)
            .filter(|(_, inner)| inner.starts_with("test/") && inner.ends_with("_test.dart"))
            .map(|_| file.to_owned())
            .into_iter()
            .collect()),
    }
}

/// The units on the short list of `part`, with the core ones a person added since the last night. A
/// unit this change removed is left out unless it is core, which its missing test then says.
fn listed(ctx: &Context, part: Part) -> Result<BTreeSet<String>> {
    let rules = TestRules::load(ctx)?;
    let core: BTreeSet<String> = rules
        .core_tests(part)
        .into_iter()
        .map(|test| test.unit.clone())
        .collect();
    let list = ShortList::load(ctx)?;
    let mut units: BTreeSet<String> = decide::units(list.places(part))
        .into_iter()
        .map(str::to_owned)
        .collect();
    if !units.is_empty() {
        let known = known_units(ctx, part)?;
        units.retain(|unit| known.contains(unit));
    }
    units.extend(core);
    Ok(units)
}

/// Every unit of `part` in the working tree.
pub fn known_units(ctx: &Context, part: Part) -> Result<BTreeSet<String>> {
    let mut units = BTreeSet::new();
    for path in crate::review::change::working_paths(ctx)? {
        units.extend(units_in(ctx, part, &path)?);
    }
    Ok(units)
}

fn edited_step(part: Part) -> &'static str {
    match part {
        Part::Kotlin => "kotlin:edited",
        Part::Panel => "panel:edited",
    }
}

fn listed_step(part: Part) -> &'static str {
    match part {
        Part::Kotlin => "kotlin:short-list",
        Part::Panel => "panel:short-list",
    }
}

/// The units `step` runs because of the change as it is now, none when it is no step that picks its
/// tests. Those it repeats because they failed here are left out: that is no part of what its result
/// is kept for, and changes while it runs.
pub fn units_of(ctx: &Context, step: &str) -> Result<BTreeSet<String>> {
    for part in Part::ALL {
        if edited_step(part) == step {
            return edited_units(ctx, part, None);
        }
        if listed_step(part) == step {
            return Ok(Selection::of(ctx, part)?.listed);
        }
    }
    Ok(BTreeSet::new())
}

/// Whether `step` runs tests that failed in this worktree and have not passed since.
pub fn has_open_failures(ctx: &Context, step: &str) -> Result<bool> {
    for part in Part::ALL {
        if edited_step(part) == step {
            return Ok(!open_failures::units(ctx, part)?.is_empty());
        }
    }
    Ok(false)
}

/// The step that runs the new and edited tests of `part`.
pub fn edited(ctx: &Context, part: Part, log: &File) -> Result<()> {
    let known = known_units(ctx, part)?;
    open_failures::forget_gone(ctx, part, |unit| known.contains(unit))?;
    run_units(ctx, part, &Selection::of(ctx, part)?.edited, log)
}

/// The step that runs the short list of `part`.
pub fn short_list(ctx: &Context, part: Part, log: &File) -> Result<()> {
    run_units(ctx, part, &Selection::of(ctx, part)?.listed, log)
}

fn run_units(ctx: &Context, part: Part, units: &BTreeSet<String>, mut log: &File) -> Result<()> {
    if units.is_empty() {
        return Ok(());
    }
    let request = Request {
        part,
        units,
        cases: Cases::Short,
        record: None,
        seed: None,
    };
    let report = unit_tests::run(ctx, &request, log, &unit_tests::in_this_group)?;
    let quarantine = Quarantine::load(ctx)?;
    open_failures::record(ctx, part, &report.ran, &quarantine)?;
    unit_tests::judge(part, &report, &quarantine, &TestRules::load(ctx)?, &mut log)
}

/// The key journeys, and every journey of a file the change touches.
fn journeys(ctx: &Context, share: Share, paths: &[PathBuf]) -> Result<()> {
    let rules = TestRules::load(ctx)?;
    let (suite, key) = match share {
        Share::JourneysGame => (Suite::Game, rules.journeys.game),
        _ => (Suite::PanelWeb, rules.journeys.browser),
    };
    let mut wanted: BTreeSet<String> = key.into_iter().collect();
    for path in paths.iter().filter(|path| tells_journeys(suite, path)) {
        // A deleted file has no journeys left.
        if let Ok(text) = fs::read_to_string(ctx.root.join(path)) {
            wanted.extend(requirements(&text));
        }
    }
    e2e::run(ctx, &E2eArgs::only(suite, wanted.into_iter().collect()))
        .with_context(|| format!("the {} journeys", suite.name()))
}

fn tells_journeys(suite: Suite, path: &Path) -> bool {
    let path = path.to_string_lossy();
    match suite {
        // The framework's own requirements are another suite.
        Suite::Game => {
            path.contains("/src/gameTest/")
                && path.ends_with(".kt")
                && !path.starts_with("services/playtest/")
        }
        _ => path.starts_with("panel/integration_test/") && path.ends_with("_test.dart"),
    }
}

/// The requirement ids a file declares: the first argument of each `scenario(` or `requirement(`.
fn requirements(text: &str) -> Vec<String> {
    let mut found = Vec::new();
    for call in ["scenario(", "requirement("] {
        for (at, _) in text.match_indices(call) {
            let argument = text[at + call.len()..].trim_start();
            let id = argument
                .strip_prefix('"')
                .and_then(|rest| rest.split_once('"'))
                .map(|(id, _)| id);
            found.extend(
                id.filter(|id| id.contains('-') && !id.contains(' '))
                    .map(str::to_owned),
            );
        }
    }
    found
}

#[cfg(test)]
mod tests;
