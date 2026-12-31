//! The `services` step. Formatting and static analysis of every module come first and are reported
//! together, so a misplaced line break never waits for the tests.

use std::fs::File;

use anyhow::{Context as _, Result};

use crate::{CommandExt as _, Context};

/// What a change needs before any of its tests is worth running: every module and its tests compile, and
/// the lint passes.
pub fn compile(ctx: &Context, log: &File) -> Result<()> {
    ctx.tool(
        "services",
        "./gradlew",
        &["lint", "testClasses", "--continue"],
    )
    .log_output(Some(log))?
    .run()
}

pub fn check(ctx: &Context, log: &File) -> Result<()> {
    ctx.tool("services", "./gradlew", &["lint", "--continue"])
        .log_output(Some(log))?
        .run()
        .context("formatting or static analysis failed, so no test ran")?;
    ctx.tool("services", "./gradlew", &["check", "--continue"])
        .log_output(Some(log))?
        .run()
}
