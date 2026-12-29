//! Harness problems as GitHub issues, so whoever hits one finds what is known about it and the
//! maintainer hears of a new one. A workflow posts the report, since GitHub tells nobody about an issue
//! they opened themselves and agents act with their developer's account
//! (`.github/workflows/tooling-report.yml` on the default branch).
//!
//! A problem is recognized by a line of its output. The issue keeps that line, and a failed step
//! looks for the lines of every known problem in its log.

use std::fs;
use std::path::Path;
use std::process::Stdio;
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result, bail, ensure};
use clap::Args;
use serde::{Deserialize, Serialize};

use crate::process::Group;
use crate::{CommandExt as _, Context, Scratch};

const WORKFLOW: &str = "tooling-report.yml";
/// The label only the workflow and maintainers set, so nobody else decides what counts as known.
const LABEL: &str = "tooling";
/// What precedes and follows the recognized line in an issue, as the workflow writes it.
const LINE_START: &str = "```text\n";
const LINE_END: &str = "\n```";
/// How long the list of known problems counts as current.
const FRESH: Duration = Duration::from_secs(10 * 60);
const LIST_LIMIT: Duration = Duration::from_secs(8);
/// A shorter line would match output that has nothing to do with the problem.
const SHORTEST_LINE: usize = 12;
const LONGEST: usize = 300;

#[derive(Args)]
pub struct ReportArgs {
    /// What goes wrong, in one sentence. It becomes the title of a public issue.
    summary: String,
    /// A line, or part of one, that the problem prints every time and nothing else prints. Later
    /// failures with it point to the issue.
    #[arg(long)]
    line: String,
    /// The check step it happened in, such as `services` or `generate`. Its last log must hold the
    /// line.
    #[arg(long)]
    step: Option<String>,
    /// Work stops because of it, so the maintainer is told again when it is already known.
    #[arg(long)]
    blocking: bool,
}

pub fn run(ctx: &Context, args: &ReportArgs) -> Result<()> {
    let summary = public("the summary", &args.summary)?;
    let line = public("the line", &args.line)?;
    ensure!(
        line.len() >= SHORTEST_LINE,
        "the line {line:?} is too short to recognize the problem by"
    );
    if let Some(step) = &args.step {
        let named = step
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || b":-".contains(&byte));
        ensure!(named, "{step:?} is no step name");
        let log = ctx
            .root
            .join(format!(".xtask/logs/{}.log", step.replace(':', "-")));
        let text = fs::read(&log).with_context(|| format!("cannot read {}", log.display()))?;
        ensure!(
            String::from_utf8_lossy(&text).contains(line),
            "{} does not hold {line:?}, so later failures would not be recognized",
            log.display()
        );
    }
    let commit = ctx
        .tool(".", "git", &["rev-parse", "--short=10", "HEAD"])
        .output_text()?;
    let fields = [
        ("summary", summary),
        ("line", line),
        ("step", args.step.as_deref().unwrap_or("none")),
        ("commit", commit.trim()),
        ("system", std::env::consts::OS),
        ("blocking", if args.blocking { "true" } else { "false" }),
    ];
    let mut dispatch = ctx.tool(".", "gh", &["workflow", "run", WORKFLOW]);
    for (name, value) in fields {
        dispatch.arg("--raw-field").arg(format!("{name}={value}"));
    }
    dispatch.run().context(
        "the report is not sent. It needs write access to the repository and its workflow on the \
         default branch; without them, put the same text in your pull request",
    )?;
    println!("reported: {summary}\nIt appears under the label `{LABEL}` within a minute.");
    Ok(())
}

/// `text` when it can be public: one line that names no folder of this machine, no address and no
/// credential. Refused instead of cleaned, since a cleaned line would no longer match the output.
fn public<'a>(what: &str, text: &'a str) -> Result<&'a str> {
    let text = text.trim();
    ensure!(!text.is_empty(), "{what} is empty");
    ensure!(
        text.chars().count() <= LONGEST,
        "{what} is longer than {LONGEST} characters"
    );
    ensure!(
        !text.contains(['\n', '\r']) && !text.contains("```"),
        "{what} must be one line without a code fence"
    );
    let private = [
        ("/Users/", "a home folder"),
        ("/home/", "a home folder"),
        ("/private/", "a folder of this machine"),
        ("eyJ", "a token"),
        ("ghp_", "a token"),
        ("gho_", "a token"),
        ("ghs_", "a token"),
        ("github_pat_", "a token"),
        ("AKIA", "a key"),
        ("PRIVATE KEY", "a key"),
        ("Bearer ", "a token"),
        ("@", "an address"),
    ];
    if let Some((found, kind)) = private.iter().find(|(part, _)| text.contains(part)) {
        bail!("{what} holds {found:?}, which looks like {kind}; the issue is public");
    }
    Ok(text)
}

/// An issue as `gh issue list --json` prints it.
#[derive(Serialize, Deserialize)]
struct Issue {
    number: u64,
    title: String,
    state: String,
    url: String,
    body: String,
}

impl Issue {
    /// The line that recognizes the problem.
    fn line(&self) -> Option<&str> {
        let (_, rest) = self.body.split_once(LINE_START)?;
        let (line, _) = rest.split_once(LINE_END)?;
        (line.len() >= SHORTEST_LINE).then_some(line)
    }
}

/// Names the known problems whose line is in the failed step's `log`. Says nothing when it finds none
/// or cannot ask: the failure itself is already reported.
pub fn known_problems(ctx: &Context, log: &Path) {
    let Some(shared) = &ctx.shared else { return };
    let (Ok(log), Ok(issues)) = (
        fs::read(log),
        issues(ctx, &shared.join("tooling-issues.json")),
    ) else {
        return;
    };
    for line in recognized(&issues, &String::from_utf8_lossy(&log)) {
        eprintln!("{line}");
    }
}

fn recognized(issues: &[Issue], log: &str) -> Vec<String> {
    issues
        .iter()
        .filter(|issue| issue.line().is_some_and(|line| log.contains(line)))
        .map(|issue| {
            let state = if issue.state == "OPEN" {
                "still open, so do not work around it silently"
            } else {
                "fixed; take the fix in with `git merge origin/tooling`"
            };
            format!(
                "  known harness problem #{}: {} ({state})\n  {}",
                issue.number, issue.title, issue.url
            )
        })
        .collect()
}

/// The known problems, asked for again when the copy at `cache` is too old.
fn issues(ctx: &Context, cache: &Path) -> Result<Vec<Issue>> {
    let fresh = fs::metadata(cache)
        .and_then(|cache| cache.modified())
        .is_ok_and(|at| at.elapsed().is_ok_and(|age| age < FRESH));
    if !fresh {
        let scratch = Scratch::new("issues")?;
        let answer = scratch.0.join("issues.json");
        let mut list = ctx.tool(
            ".",
            "gh",
            &[
                "issue",
                "list",
                "--label",
                LABEL,
                "--state",
                "all",
                "--limit",
                "200",
                "--json",
                "number,title,state,url,body",
            ],
        );
        list.stdin(Stdio::null())
            .stdout(fs::File::create(&answer)?)
            .stderr(Stdio::null());
        let status = Group::spawn(&mut list)?.wait(Some(Instant::now() + LIST_LIMIT))?;
        ensure!(status.success(), "gh issue list exited with {status}");
        if let Some(folder) = cache.parent() {
            fs::create_dir_all(folder)?;
        }
        fs::copy(&answer, cache)?;
    }
    Ok(serde_json::from_slice(&fs::read(cache)?)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn issue(state: &str, line: &str) -> Issue {
        Issue {
            number: 7,
            title: "Generating fails".to_owned(),
            state: state.to_owned(),
            url: "https://example.org/7".to_owned(),
            body: format!("Reports: 2\n\n{LINE_START}{line}{LINE_END}\n\nLast step: generate"),
        }
    }

    #[test]
    fn a_failure_names_the_known_problem_whose_line_it_printed() {
        let issues = [
            issue("OPEN", "requires the Flutter SDK"),
            issue("CLOSED", "objective_c.dylib is missing"),
        ];
        let log = "Because panel requires the Flutter SDK, version solving failed.\n";
        let [found] = &recognized(&issues, log)[..] else {
            panic!("one problem")
        };
        assert!(
            found.contains("#7: Generating fails (still open"),
            "{found}"
        );

        let [found] = &recognized(&issues, "objective_c.dylib is missing")[..] else {
            panic!("one problem")
        };
        assert!(found.contains("git merge origin/tooling"), "{found}");
        assert!(recognized(&issues, "exit status: 1").is_empty());
    }

    #[test]
    fn an_issue_without_a_usable_line_recognizes_nothing() {
        let mut open = issue("OPEN", "error");
        assert!(recognized(std::slice::from_ref(&open), "error").is_empty());
        open.body = "Somebody rewrote this.".to_owned();
        assert!(recognized(&[open], "Somebody rewrote this.").is_empty());
    }

    #[test]
    fn what_would_expose_the_machine_or_a_secret_is_refused() {
        for (text, reason) in [
            ("cannot read /Users/someone/panel", "a home folder"),
            ("token eyJhbGciOi refused", "a token"),
            ("mail someone@example.org", "an address"),
            ("two\nlines", "one line"),
            ("", "empty"),
        ] {
            let refused = public("the line", text).unwrap_err().to_string();
            assert!(refused.contains(reason), "{text:?}: {refused}");
        }
        let line = " requires the Flutter SDK, version solving failed ";
        assert_eq!(public("the line", line).unwrap(), line.trim());
    }
}
