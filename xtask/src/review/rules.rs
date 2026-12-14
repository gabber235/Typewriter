//! The project rules (ast-grep, sgconfig.yml): what the language linters do not catch. The
//! `quality` step (`review gate`) reports their matches on the lines a change added.

use std::path::{Path, PathBuf};

use anyhow::{Context as _, Result, anyhow, bail};
use serde::Deserialize;

use super::change::{Change, Status};
use crate::Context;

/// Whether a finding fails the gate or only shows: a rule's `error` or `warning` severity.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Severity {
    Gate,
    Flag,
}

/// A rule match on a changed line, with the hint that says what to do about it.
pub struct Finding {
    pub file: PathBuf,
    pub line: u32,
    pub message: String,
    pub fix: String,
    pub severity: Severity,
}

/// One ast-grep match.
#[derive(Deserialize)]
pub struct RuleMatch {
    pub file: PathBuf,
    pub range: RuleRange,
    #[serde(rename = "ruleId")]
    pub rule: String,
    pub severity: String,
    pub message: String,
    pub note: Option<String>,
}

#[derive(Deserialize)]
pub struct RuleRange {
    pub start: RulePosition,
    pub end: RulePosition,
}

#[derive(Deserialize)]
pub struct RulePosition {
    /// 0 based.
    pub line: u32,
}

/// The project rules (sgconfig.yml) over `files`.
pub fn scan_rules(ctx: &Context, files: &[&Path]) -> Result<Vec<RuleMatch>> {
    if files.is_empty() {
        return Ok(Vec::new());
    }
    let output = ctx
        .tool(".", "ast-grep", &["scan", "--json=stream"])
        .args(files)
        .output()
        .context("cannot start ast-grep; it is part of the devenv shell")?;
    // ast-grep exits with 1 when a rule of error severity matched; the matches are the result.
    if !matches!(output.status.code(), Some(0 | 1)) {
        bail!(
            "ast-grep scan failed with {}: {}",
            output.status,
            String::from_utf8_lossy(&output.stderr).trim()
        );
    }
    let output = String::from_utf8_lossy(&output.stdout);
    output
        .lines()
        .filter(|line| !line.is_empty())
        .map(|line| {
            serde_json::from_str(line).map_err(|error| anyhow!("ast-grep printed {line}: {error}"))
        })
        .collect()
}

/// The rule matches on the lines `change` added: swallowed errors, silent fallbacks, disabled
/// tests.
pub fn findings(ctx: &Context, change: &Change) -> Result<Vec<Finding>> {
    let files: Vec<&Path> = change
        .files
        .iter()
        .filter(|file| file.status != Status::Deleted)
        .map(|file| file.path.as_path())
        .collect();
    Ok(scan_rules(ctx, &files)?
        .into_iter()
        .filter(|hit| {
            change.touches_range(&hit.file, hit.range.start.line + 1, hit.range.end.line + 1)
        })
        .map(|hit| Finding {
            line: hit.range.start.line + 1,
            message: format!("{}: {}", hit.rule, hit.message),
            fix: hit
                .note
                .unwrap_or_else(|| "Follow the rule's message.".to_string()),
            severity: if hit.severity == "error" {
                Severity::Gate
            } else {
                Severity::Flag
            },
            file: hit.file,
        })
        .collect())
}
