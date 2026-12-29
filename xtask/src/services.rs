//! The `services` step. Formatting and static analysis of every module come first and are reported
//! together, so a misplaced line break never waits for the tests.

use std::fs::File;

use anyhow::{Context as _, Result};

use crate::{CommandExt as _, Context};

pub const DESCRIBE: &str = "cd services && ./gradlew lint --continue, then ./gradlew check \
                            --continue once that passed";

pub fn check(ctx: &Context, log: &File) -> Result<()> {
    ctx.tool("services", "./gradlew", &["lint", "--continue"])
        .log_output(Some(log))?
        .run()
        .context("formatting or static analysis failed, so no test ran")?;
    ctx.tool("services", "./gradlew", &["check", "--continue"])
        .log_output(Some(log))?
        .run()
}
