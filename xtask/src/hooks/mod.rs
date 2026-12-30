//! The hooks' rules: git's, and those of the coding agents ([`agent`]). devenv's `git-hooks` module
//! registers `commit-msg` and `pre-commit` on shell entry (devenv.nix) and each runs
//! `cargo xtask hook <name>`, so the hook, CI and an agent checking its own commits run the same Rust.
//! Nothing here installs hooks or touches git config.

mod agent;
pub(crate) mod commit_msg;
pub(crate) mod pre_commit;

use std::fs;
use std::path::PathBuf;

use anyhow::{Context as _, Result};
use clap::Subcommand;

use crate::Context;

#[derive(Subcommand)]
pub enum HookCommand {
    /// Checks a commit message file (the hook), or every commit in `--range base..head` (CI).
    CommitMsg {
        #[arg(required_unless_present = "range")]
        file: Option<PathBuf>,
        #[arg(long, conflicts_with = "file")]
        range: Option<String>,
    },
    /// Reads what a coding agent is about to run or edit on standard input, as Claude Code and Codex hand it
    /// to a hook, and refuses what goes around the harness.
    Agent,
    /// Checks the staged files only: no generated output, Rust and Dart formatted.
    PreCommit,
}

pub fn run(ctx: &Context, command: HookCommand) -> Result<()> {
    match command {
        HookCommand::CommitMsg {
            range: Some(range), ..
        } => commit_msg::check_range(ctx, &range),
        HookCommand::CommitMsg {
            file: Some(file), ..
        } => {
            let message = fs::read_to_string(&file)
                .with_context(|| format!("cannot read {}", file.display()))?;
            commit_msg::check(&commit_msg::Scopes::load(ctx)?, &message)
        }
        HookCommand::CommitMsg { .. } => unreachable!("clap requires a file or --range"),
        HookCommand::Agent => agent::check(),
        HookCommand::PreCommit => pre_commit::check(ctx),
    }
}
