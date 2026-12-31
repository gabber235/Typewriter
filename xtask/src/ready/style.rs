//! Fixes the style of the files a change touches, so nobody spends a round on a line break.

use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;

use anyhow::{Context as _, Result};

use crate::gradle::{BUILD_LOGIC, Projects};
use crate::graph::{self, Area, KOTLIN_COMPILE};
use crate::hooks::pre_commit::rustfmt;
use crate::lock::HeavyTurn;
use crate::{CommandExt as _, Context, generate};

pub fn fix(ctx: &Context, paths: &[PathBuf]) -> Result<()> {
    let present: Vec<&str> = paths
        .iter()
        .filter(|path| ctx.root.join(path).is_file())
        .filter_map(|path| path.to_str())
        .collect();
    let ending = |ending: &str| -> Vec<&str> {
        present
            .iter()
            .copied()
            .filter(|path| path.ends_with(ending))
            .collect()
    };
    for (edition, files) in by_edition(ctx, &ending(".rs")) {
        rustfmt()
            .args(["--edition", &edition])
            .args(files)
            .current_dir(&ctx.root)
            .run()?;
    }
    let dart = ending(".dart");
    if !dart.is_empty() {
        // Its summary is no news.
        ctx.tool(".", "dart", &["format", "--output=write", "--show=none"])
            .args(dart)
            .output_text()?;
    }
    kotlin(ctx, &ending(".kt"))
}

fn by_edition<'a>(ctx: &Context, files: &[&'a str]) -> BTreeMap<String, Vec<&'a str>> {
    let mut editions: BTreeMap<String, Vec<&str>> = BTreeMap::new();
    for file in files {
        let edition = crate::hooks::pre_commit::crate_edition(&ctx.root.join(file));
        editions
            .entry(edition.unwrap_or_else(|| "2024".to_owned()))
            .or_default()
            .push(file);
    }
    editions
}

/// Gradle starts slowly, so files that already passed the lint are left alone.
fn kotlin(ctx: &Context, files: &[&str]) -> Result<()> {
    let projects = Projects::load(ctx)?;
    let mut tasks = BTreeSet::new();
    for file in files {
        // A file outside the projects has no task of its own, and the build logic applies no formatter.
        let project = file
            .strip_prefix("services/")
            .and_then(|file| file.split_once("/src/"))
            .filter(|(folder, _)| *folder != BUILD_LOGIC)
            .and_then(|(folder, _)| projects.at(folder).ok());
        tasks.extend(project.map(|project| format!("{project}:ktlintFormat")));
    }
    if tasks.is_empty() || graph::has_passed(ctx, KOTLIN_COMPILE)? {
        return Ok(());
    }
    // The formatter reads the generated sources too, which a merge or a new worktree leaves out of date.
    generate::generate(ctx, &graph::sources(&[Area::Services]))?;
    let mut turn = HeavyTurn::acquire("kotlin:format")?;
    let formatted = ctx
        .tool("services", "./gradlew", &["--continue", "--quiet"])
        .args(tasks)
        .output_text()
        .context("ktlint cannot fix this by itself");
    turn.record_outcome(formatted.is_ok());
    // The lint of the compile step names what is left, with its place.
    if let Err(error) = formatted {
        eprintln!("{error:#}");
    }
    Ok(())
}
