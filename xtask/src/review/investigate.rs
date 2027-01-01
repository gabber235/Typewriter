//! Questions an agent asks about what its change left behind: where a replaced term still appears,
//! and which files of a family the change did not touch. Each command answers one question with
//! facts read from the code at base and head. Judgment stays with the agent; nothing here decides
//! what is a gap.

mod inventory;
mod print;

use std::path::PathBuf;

use anyhow::Result;
use clap::Subcommand;
use serde::Serialize;

use crate::Context;

#[derive(Subcommand)]
pub enum InvestigateCommand {
    /// Where each term still appears at head, in every file type, and how often it appeared at
    /// base: what a replaced concept left behind.
    Leftovers {
        #[arg(required = true)]
        terms: Vec<String>,
    },
    /// Files beside a changed or deleted path with its extension, untouched or changed: the rest of
    /// a family the change only partly replaced.
    Siblings { path: PathBuf },
}

/// Runs one question and prints its answer, as JSON when `json`.
pub fn run(
    ctx: &Context,
    command: InvestigateCommand,
    base: Option<&str>,
    json: bool,
) -> Result<()> {
    match command {
        InvestigateCommand::Leftovers { terms } => emit(
            json,
            &inventory::leftovers(ctx, &terms, base)?,
            print::leftovers,
        ),
        InvestigateCommand::Siblings { path } => emit(
            json,
            &inventory::siblings(ctx, &path, base)?,
            print::siblings,
        ),
    }
}

fn emit<T: Serialize>(json: bool, facts: &T, print: fn(&T) -> String) -> Result<()> {
    if json {
        println!("{}", serde_json::to_string_pretty(facts)?);
    } else {
        print!("{}", print(facts));
    }
    Ok(())
}
