//! What the Kotlin services need before their tests run.

use std::fs::File;

use anyhow::Result;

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
