//! `cargo xtask evidence`: records end to end runs on a virtual display, and stages the public
//! projection of their results that the full tier uploads.

mod captions;
mod record;
mod stage;

use std::path::PathBuf;

use anyhow::Result;
use clap::Subcommand;

pub(crate) use self::record::file_name;
pub use self::record::{Recorded, record_with};
pub(crate) use self::record::{SCREEN, WindowMargins};
use crate::Context;

/// Where the runners write their `TestRun`s, relative to the repository root.
pub const RESULTS: &str = ".xtask/results";

#[derive(Subcommand)]
pub enum EvidenceCommand {
    /// Runs a command that writes a `TestRun` to <OUT>/test_run.json; on Linux it runs on a
    /// virtual display that is recorded and cut into one clip per case.
    Record {
        /// The evidence folder: the `TestRun`, the recording and the clips.
        #[arg(long)]
        out: PathBuf,
        /// Provides the display without recording it (the Minecraft client records itself).
        #[arg(long)]
        display_only: bool,
        /// A program to run on the display next to the command, for example
        /// `--with "chromedriver --port=4444"`.
        #[arg(long = "with")]
        companions: Vec<String>,
        #[arg(last = true, required = true)]
        command: Vec<String>,
    },
    /// Writes the public projection of the results folder to `.xtask/public`, which the full
    /// tier uploads; refuses when it would hold a known secret.
    Stage,
}

pub fn run(ctx: &Context, command: EvidenceCommand) -> Result<()> {
    match command {
        EvidenceCommand::Record {
            out,
            display_only,
            companions,
            command,
        } => {
            let recorded = companions.iter().fold(
                Recorded {
                    video: !display_only,
                    ..Recorded::video(command)
                },
                |recorded, line| recorded.with(line.split_whitespace().map(String::from).collect()),
            );
            let run = record::record(ctx, &ctx.root.join(out), recorded)?;
            println!("recorded {} cases", run.cases.len());
            Ok(())
        }
        EvidenceCommand::Stage => stage::stage(ctx),
    }
}
