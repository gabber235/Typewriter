//! `cargo xtask test --night <date>/<n>`: what a night found broken, on the files as they are here.

use std::collections::BTreeSet;
use std::fs;

use anyhow::{Context as _, Result, bail};

use super::history::History;
use super::incident::{Incident, Section, is_only_of_the_night};
use crate::e2e::{self, E2eArgs, Suite};
use crate::graph;
use crate::lock::HeavyTurn;
use crate::process::{self, Group};
use crate::review::change;
use crate::short_list::Part;
use crate::unit_tests::{self, Cases, Request};
use crate::{Context, generate};

pub fn run(ctx: &Context, id: &str) -> Result<()> {
    process::install_interrupt_handler();
    let incidents = History::fetched(ctx).incidents()?;
    let Some(incident) = incidents.iter().find(|it| it.id == id) else {
        let last: Vec<&str> = incidents
            .iter()
            .rev()
            .take(5)
            .map(|it| it.id.as_str())
            .collect();
        bail!(
            "no night found {id:?}; the last ones are {}",
            last.join(", ")
        );
    };
    let head = change::commit(ctx, "HEAD")?;
    println!(
        "it failed on {}, and this repeats it on {}",
        short(&incident.commit),
        short(&head)
    );
    match incident.section.short_list() {
        Some(part) => units(ctx, part, incident),
        None => suites(ctx, incident),
    }
}

fn short(commit: &str) -> &str {
    commit.get(..10).unwrap_or(commit)
}

fn units(ctx: &Context, part: Part, incident: &Incident) -> Result<()> {
    let units: BTreeSet<String> = incident
        .sightings
        .iter()
        .filter(|seen| incident.section.repeats(&seen.test))
        .map(|seen| seen.test.unit.clone())
        .collect();
    let of_the_night = incident
        .sightings
        .iter()
        .any(|seen| is_only_of_the_night(&seen.test));
    if units.is_empty() && !of_the_night {
        bail!("it is a step and no test: `cargo xtask ready` runs it");
    }
    generate::generate(ctx, &graph::sources_of(part))?;
    let request = Request {
        part,
        units: &units,
        cases: Cases::Full,
        record: None,
        seed: incident.seed.as_deref(),
    };
    let mut turn = HeavyTurn::acquire(&format!("test {}", part.name()))?;
    let logs = ctx.root.join(".xtask/logs");
    fs::create_dir_all(&logs)?;
    let path = logs.join("test.log");
    if of_the_night {
        let ended = generate::compare_with_nothing_kept(ctx, &unit_tests::log(&path)?);
        turn.record_outcome(ended.is_ok());
        return ended;
    }
    let report = unit_tests::run(ctx, &request, &unit_tests::log(&path)?, &|command| {
        Group::spawn(command)?.wait(None)
    })?;
    turn.record_outcome(report.trouble.is_none());
    if let Some(trouble) = report.trouble {
        bail!("{trouble}\n  full log: {}", path.display());
    }
    let mut fails = 0;
    for seen in &incident.sightings {
        let Some(ran) = report.ran.iter().find(|it| it.test == seen.test) else {
            println!("gone    {}", seen.test);
            continue;
        };
        match &ran.failure {
            None => println!("passes  {}", seen.test),
            Some(broken) => {
                fails += 1;
                println!("FAILS   {}\n{}", seen.test, broken.message);
            }
        }
    }
    if fails > 0 {
        bail!("{fails} still fail; full log: {}", path.display());
    }
    Ok(())
}

fn suites(ctx: &Context, incident: &Incident) -> Result<()> {
    let known = [
        Suite::Panel,
        Suite::PanelWeb,
        Suite::Full,
        Suite::Game,
        Suite::Playtest,
        Suite::OldestPaper,
    ];
    let seen = incident.sightings.first().context("it names no test")?;
    let Some(suite) = known.into_iter().find(|it| it.name() == seen.test.unit) else {
        bail!(
            "{} is a step of `cargo xtask ready`, which runs it again",
            seen.test.unit
        );
    };
    if incident.section == Section::Full {
        bail!("the full deployment only runs on GitHub, never in a worktree");
    }
    let ids = incident
        .sightings
        .iter()
        .filter(|it| it.test.unit == seen.test.unit)
        .map(|it| it.test.name.clone())
        .collect();
    e2e::run(ctx, &E2eArgs::only(suite, ids))
}
