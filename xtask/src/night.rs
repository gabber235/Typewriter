//! The night: every test in its full form, what its failures mean, the short list for the coming day and
//! the message about it. The rules are pure functions over what the runs measured ([`history`]).

pub mod history;
pub mod incident;
mod judge;
mod lab;
mod list;
mod message;
pub mod repeat;
mod run;

use std::cell::RefCell;
use std::path::PathBuf;

use anyhow::{Context as _, Result, bail, ensure};
use clap::Subcommand;
use jiff::Zoned;
use jiff::civil::Date;

use self::history::{History, Sections};
use self::incident::Section;
use crate::review::change;
use crate::{Context, process};

/// Names the night when it starts before midnight and ends after it.
const NIGHT_DATE: &str = "NIGHT_DATE";

#[derive(Subcommand)]
pub enum NightCommand {
    /// Runs every test of one part in its full form and writes what it found.
    Run {
        #[arg(long, value_enum)]
        part: Section,
        /// Where `facts.json` and `lines.tsv` go.
        #[arg(long)]
        out: PathBuf,
    },
    /// Finds out which failures are mistakes and whose, from the facts of every part below a folder.
    Judge {
        #[arg(long)]
        facts: PathBuf,
        /// A checkout of the `test-history` branch.
        #[arg(long)]
        history: PathBuf,
    },
    /// Writes the short list and the quarantine that follow from the nights so far.
    List {
        #[arg(long)]
        history: PathBuf,
    },
    /// Prints the Discord message about the last night, or nothing when all is well.
    Message {
        #[arg(long)]
        history: PathBuf,
    },
}

pub fn command(ctx: &Context, command: NightCommand) -> Result<()> {
    match command {
        NightCommand::Run { part, out } => run::run(ctx, part, &out),
        NightCommand::Judge { facts, history } => judge_night(ctx, &facts, &history),
        NightCommand::List { history } => list::write(ctx, &History::Checkout(&history)),
        NightCommand::Message { history } => {
            let history = History::Checkout(&history);
            let nights = history.nights()?;
            let night = *nights.last().context("no night has run yet")?;
            let before = match nights.iter().rev().nth(1) {
                Some(before) => history.facts(*before)?,
                None => Sections::new(),
            };
            let message = message::message(
                night,
                &history.facts(night)?,
                &before,
                &history.incidents()?,
                &history.list_change(night)?,
                std::env::var("NIGHT_RUN").ok().as_deref(),
            );
            if let Some(message) = message {
                println!("{message}");
            }
            Ok(())
        }
    }
}

fn judge_night(ctx: &Context, facts: &std::path::Path, folder: &std::path::Path) -> Result<()> {
    process::install_interrupt_handler();
    let (sections, lines) = history::collected(facts)?;
    ensure!(
        !sections.is_empty(),
        "there are no facts in {}",
        facts.display()
    );
    let head = change::commit(ctx, "HEAD")?;
    for (section, found) in &sections {
        ensure!(
            found.commit == head,
            "{} ran on {}, not on the commit checked out here ({head})",
            section.name(),
            found.commit
        );
    }
    let date = match std::env::var(NIGHT_DATE) {
        Ok(date) => date
            .parse::<Date>()
            .with_context(|| format!("{NIGHT_DATE} is {date:?}, which is no date"))?,
        Err(_) => Zoned::now().date(),
    };
    let history = History::Checkout(folder);
    let mut earlier = Vec::new();
    for night in history.nights()?.into_iter().rev().filter(|it| *it < date) {
        earlier.push(judge::Earlier {
            sections: history.facts(night)?,
        });
    }
    // Kept before the search for who broke what, which can fail or run out of time.
    history.save_facts(date, &sections)?;
    history.save_lines(date, &lines)?;
    let mut incidents = history.incidents()?;
    // Judging a night again starts over.
    incidents.retain(|it| it.found != date);
    let night = judge::Night {
        date,
        sections: &sections,
        earlier: &earlier,
    };
    let trunk = lab::Trunk {
        ctx,
        listed: RefCell::new(None),
    };
    let mut lab = lab::Checkout::new(ctx)?;
    let judged = judge::judge(&night, &mut incidents, &mut lab, &trunk);
    history.save_incidents(&incidents)?;
    if process::interrupted() {
        bail!("interrupted");
    }
    judged
}
