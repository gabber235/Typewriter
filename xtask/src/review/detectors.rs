//! Each detector maps one way agent written code goes wrong to findings on changed lines. Project
//! rules come from ast-grep. The `quality` step (`review gate`) runs them all.

use std::path::{Path, PathBuf};

use anyhow::{Context as _, Result, anyhow, bail};
use serde::{Deserialize, Serialize};

use super::change::{Change, Status};
use crate::Context;

/// Name parts that mark a second version of a concept rather than a new one.
const VERSION_MARKERS: &[&str] = &[
    "new", "old", "legacy", "next", "alt", "better", "improved", "fixed", "temp", "tmp",
];

/// Whether a finding fails the gate or only shows.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Severity {
    Gate,
    Flag,
}

/// A detector hit on a changed line, with the hint that says what to do about it.
#[derive(Serialize)]
pub struct Finding {
    pub detector: &'static str,
    pub file: PathBuf,
    pub line: u32,
    pub message: String,
    pub fix: String,
    pub severity: Severity,
}

/// A detector: the findings it reports on the change's changed lines.
pub type Detector = fn(&Context, &Change) -> Result<Vec<Finding>>;

pub const DETECTORS: &[Detector] = &[
    // Swallowed errors, silent fallbacks, disabled tests: project rules (ast-grep).
    rules,
];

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

fn rules(ctx: &Context, change: &Change) -> Result<Vec<Finding>> {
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
            detector: "rules",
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

/// A name without its version markers (`FooV2`, `NewFoo`, `legacy_foo` all give `foo`); compared
/// case and separator insensitively.
pub fn concept(name: &str) -> String {
    let words = words(name);
    let marker = |word: &String| {
        VERSION_MARKERS.contains(&word.as_str())
            || word.chars().all(|c| c.is_ascii_digit())
            || (word.len() > 1
                && word.starts_with('v')
                && word[1..].chars().all(|c| c.is_ascii_digit()))
    };
    let mut kept: &[String] = &words;
    while kept.len() > 1 && marker(&kept[0]) {
        kept = &kept[1..];
    }
    while kept.len() > 1 && marker(&kept[kept.len() - 1]) {
        kept = &kept[..kept.len() - 1];
    }
    kept.concat()
}

/// The lowercase words of a camel case or snake case name; a version suffix like `V2` is a word.
pub fn words(name: &str) -> Vec<String> {
    let mut words: Vec<String> = Vec::new();
    let mut previous: Option<char> = None;
    for c in name.chars() {
        let boundary = match previous {
            None => true,
            Some(previous) => {
                c == '_'
                    || previous == '_'
                    || (c.is_uppercase() && !previous.is_uppercase())
                    || (c.is_ascii_digit()
                        && !previous.is_ascii_digit()
                        && previous != 'V'
                        && previous != 'v')
            }
        };
        if c != '_' {
            if boundary || words.is_empty() {
                words.push(String::new());
            }
            if let Some(word) = words.last_mut() {
                word.extend(c.to_lowercase());
            }
        }
        previous = Some(c);
    }
    words.retain(|word| !word.is_empty());
    words
}
