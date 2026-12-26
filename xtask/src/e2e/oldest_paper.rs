//! `cargo xtask e2e oldest-paper`: Typewriter on the oldest Paper it supports. The suite's stack
//! deploys a test only extension (`services/testing/oldest-paper`) to its Realm, and Gradle runs
//! that Paper with the Typewriter loader until the extension, inside the engine the loader started
//! there, checked the item codecs against the server's own, saw the engine reported active and
//! stopped the server. The report it leaves becomes the suite's run file. A server that leaves none
//! refused the plugin or never got an engine, which its log explains.
//!
//! It is slow and guards a release that no longer changes, so only who asks for it runs it: it is in
//! no pull request's plan ([`crate::graph`]), and its Gradle module is in no other build.

use std::fs;
use std::path::Path;
use std::process::ExitStatus;
use std::time::Duration;

use anyhow::{Context as _, Result, bail};

use super::{E2eArgs, game};
use crate::results::{
    self, Attempt, AttemptPolicy, Failure, Outcome, Quarantine, RunEnd, TestCase, TestRun,
};
use crate::skirout::base::harness::v1::test_run::Runner;
use crate::stack::{self, typewriter};
use crate::{CommandExt as _, Context, evidence, lock};

/// Its name on the command line and its results folder.
const NAME: &str = "oldest-paper";

/// The report of the checks in the run's logs folder.
const REPORT: &str = "report.tsv";

/// Paper's log in the run's logs folder, under the name `cargo xtask evidence stage` publishes.
const PAPER_LOG: &str = "paper.log";

/// How long the stack lets the server's Gradle run, its build included; the server itself gets ten
/// minutes of it (`runOldestPaper`).
const BUDGET: Duration = Duration::from_secs(30 * 60);

/// Runs the oldest Paper against its stack and reports what its engine found there.
pub(super) fn run(ctx: &Context, args: &E2eArgs) -> Result<()> {
    runs_whole(args)?;
    let shown = Path::new(evidence::RESULTS).join(NAME);
    let evidence = ctx.root.join(&shown);
    let quarantine = Quarantine::load(ctx)?;
    let commit = ctx
        .tool(".", "git", &["rev-parse", "HEAD"])
        .output_text()?
        .trim()
        .to_owned();
    let keep = ctx.root.join(super::STACK_EVIDENCE).join(NAME);
    let ((run, file, gradle), _) =
        stack::run_keeping_evidence(ctx, &typewriter::oldest_paper(), BUDGET, &keep, |stack| {
            let turn = game::begin_turn(
                Path::new(lock::HEAVY_LOCK),
                &format!("e2e {NAME}"),
                &evidence,
            )?;
            let started_at_millis = game::now_millis();
            let arguments = gradle_args(&turn.logs);
            let mut command = ctx.tool(
                "services",
                "./gradlew",
                &arguments.iter().map(String::as_str).collect::<Vec<_>>(),
            );
            let gradle = stack
                .run_command(&mut command)
                .context("cannot run Gradle for the oldest Paper")?;
            let run = TestRun {
                commit,
                started_at_millis,
                logs: turn.logs.strip_prefix(&evidence)?.display().to_string(),
                ..read_run(&turn.logs)?
            };
            results::write(&run, &turn.file)?;
            Ok((run, turn.file.clone(), gradle))
        })?;
    judge(&run, gradle, &quarantine, &shown)?;
    println!(
        "{NAME}: {} checks passed ({})",
        run.cases.len(),
        file.display()
    );
    Ok(())
}

/// Refuses what only the suites with requirements of their own can do: the server checks everything
/// once, so ignoring these would claim more or less than ran.
fn runs_whole(args: &E2eArgs) -> Result<()> {
    if !args.only.is_empty() || args.repeat.get() > 1 || args.clients.is_some() {
        bail!(
            "the {NAME} suite runs all its checks once and starts no client, so it takes no --only, --repeat or --clients"
        );
    }
    Ok(())
}

/// What Gradle runs: the oldest Paper, leaving its report and its log in `logs`.
fn gradle_args(logs: &Path) -> Vec<String> {
    let (property, value) = typewriter::OLDEST_PAPER_PROPERTY;
    vec![
        "--console=plain".to_owned(),
        ":oldest-paper:runOldestPaper".to_owned(),
        format!("-P{property}={value}"),
        format!("-PoldestPaper.report={}", logs.join(REPORT).display()),
        format!("-PoldestPaper.log={}", logs.join(PAPER_LOG).display()),
    ]
}

/// The run whose report lies in `logs`, a folder no earlier run wrote into.
fn read_run(logs: &Path) -> Result<TestRun> {
    let report = logs.join(REPORT);
    let (cases, end) = if report.exists() {
        let text = fs::read_to_string(&report)
            .with_context(|| format!("cannot read {}", report.display()))?;
        let cases = text
            .lines()
            .map(case)
            .collect::<Result<_>>()
            .with_context(|| format!("{} is no report", report.display()))?;
        (cases, RunEnd::Completed)
    } else {
        let why = format!(
            "the server left no report, so it refused the plugin, never got an engine or stopped early; see {}",
            logs.join(PAPER_LOG).display()
        );
        (Vec::new(), RunEnd::CouldNotRun(why))
    };
    Ok(TestRun {
        runner: Runner::Game,
        attempt_policy: AttemptPolicy::Exactly(1),
        cases,
        end,
        ..TestRun::default()
    })
}

/// The check one line of the report tells of (`CheckReport.kt`): its outcome, its name and, when it
/// failed, why.
fn case(line: &str) -> Result<TestCase> {
    let (name, outcome) = match line.split('\t').collect::<Vec<_>>()[..] {
        ["passed", name] => (name, Outcome::Passed),
        ["failed", name, why] => (
            name,
            Outcome::Failed(Box::new(Failure {
                message: why.to_owned(),
                ..Failure::default()
            })),
        ),
        _ => bail!("`{line}` names no outcome of a check"),
    };
    Ok(TestCase {
        id: name.to_owned(),
        attempts: vec![Attempt {
            outcome,
            ..Attempt::default()
        }],
        ..TestCase::default()
    })
}

/// The suite's verdict: every check held, there were some, and the server stopped as it should.
fn judge(run: &TestRun, gradle: ExitStatus, quarantine: &Quarantine, shown: &Path) -> Result<()> {
    results::report(run, quarantine, Some(shown), &mut std::io::stderr())?;
    if run.cases.is_empty() {
        bail!("{NAME}: the server's report holds no check");
    }
    if !gradle.success() {
        bail!(
            "{NAME}: every check passed, but Gradle failed with {gradle}; its output above and {} say why",
            shown.join(&run.logs).join(PAPER_LOG).display()
        );
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::e2e::Suite;
    use crate::graph;
    use crate::test_support::{TempRoot, e2e_args, exited, refusal};

    fn judged(root: &TempRoot, gradle: i32) -> Result<()> {
        judge(
            &read_run(&root.path("logs/1")).unwrap(),
            exited(gradle),
            &Quarantine::default(),
            Path::new("results/oldest-paper"),
        )
    }

    #[test]
    fn a_report_whose_checks_all_held_passes() {
        let root = TempRoot::new();
        root.write(
            "logs/1/report.tsv",
            "passed\ta ticket\npassed\tthe engine\n",
        );

        assert!(judged(&root, 0).is_ok());
    }

    #[test]
    fn a_check_that_failed_fails_the_suite_and_keeps_its_reason() {
        let root = TempRoot::new();
        root.write(
            "logs/1/report.tsv",
            "passed\tthe engine\nfailed\ta ticket\tit lost its name\n",
        );

        let run = read_run(&root.path("logs/1")).unwrap();

        let Outcome::Failed(failure) = &run.cases[1].attempts[0].outcome else {
            panic!("the ticket failed: {run:?}")
        };
        assert_eq!(failure.message, "it lost its name");
        assert!(refusal(judged(&root, 0)).contains("a ticket"));
    }

    #[test]
    fn a_server_that_left_no_report_could_not_run_even_when_gradle_passed() {
        let root = TempRoot::new();
        root.write("logs/1/paper.log", "Unsupported API version");

        let error = refusal(judged(&root, 0));

        assert!(error.contains("left no report"), "{error}");
        assert!(error.contains("paper.log"), "{error}");
    }

    #[test]
    fn an_empty_report_and_a_line_that_is_no_check_prove_nothing() {
        let root = TempRoot::new();
        root.write("logs/1/report.tsv", "");
        assert!(refusal(judged(&root, 0)).contains("holds no check"));

        root.write("logs/1/report.tsv", "perhaps\ta ticket\n");
        let error = format!("{:#}", read_run(&root.path("logs/1")).unwrap_err());
        assert!(error.contains("perhaps"), "{error}");
    }

    #[test]
    fn a_server_that_ended_badly_after_its_checks_fails_the_suite() {
        let root = TempRoot::new();
        root.write("logs/1/report.tsv", "passed\ta ticket\n");

        assert!(refusal(judged(&root, 1)).contains("Gradle failed"));
    }

    #[test]
    fn gradle_gets_the_opt_in_and_where_the_report_and_the_log_go() {
        assert_eq!(
            gradle_args(Path::new("/repo/logs/4")),
            [
                "--console=plain",
                ":oldest-paper:runOldestPaper",
                "-Ptypewriter.oldestPaper=true",
                "-PoldestPaper.report=/repo/logs/4/report.tsv",
                "-PoldestPaper.log=/repo/logs/4/paper.log",
            ]
        );
    }

    #[test]
    fn the_suite_runs_only_whole_and_in_no_pull_request() {
        assert!(runs_whole(&e2e_args(&["oldest-paper"]).unwrap()).is_ok());
        for asked in [
            ["--only", "a ticket"],
            ["--repeat", "2"],
            ["--clients", "1"],
        ] {
            let args = e2e_args(&["oldest-paper", asked[0], asked[1]]).unwrap();
            assert!(refusal(runs_whole(&args)).contains(asked[0]), "{asked:?}");
        }
        assert!(graph::ci_shards(Suite::OldestPaper).is_none());
    }
}
