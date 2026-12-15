//! The measured seconds of each scenario of the panel suites ([`TIMES`]), which place every
//! scenario of a split suite in its shard so that the shards finish together. The scenario runner
//! splits by them (`panel/integration_test/support/scenario_selection.dart`); the file is
//! committed, so every shard of one run reads the same times and computes the same split. A whole
//! run with `--record-times` writes what it measured.

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize};

use super::Suite;
use crate::results::{Outcome, TestRun};

/// The times file, relative to the repository root.
pub const TIMES: &str = "panel/integration_test/scenario_times.toml";

/// What heads the file, since its tables are rewritten whole.
const HEADER: &str = "\
# The seconds each scenario of a panel suite took when last measured, by suite and scenario id.
# A split suite places its scenarios in shards by these, longest first, so the shards finish
# together. A scenario without a time weighs as the median one, and a time of a removed scenario
# weighs nothing, so a stale file only makes the shards less even. Refresh it with a whole run:
# `cargo xtask e2e panel-web --record-times`.
";

/// Seconds by scenario id, by suite name.
#[derive(Default, Deserialize, Serialize, Debug, PartialEq, Eq)]
#[serde(transparent)]
pub struct ScenarioTimes(BTreeMap<String, BTreeMap<String, u32>>);

impl ScenarioTimes {
    pub fn load(root: &Path) -> Result<Self> {
        let path = root.join(TIMES);
        let text =
            fs::read_to_string(&path).with_context(|| format!("cannot read {}", path.display()))?;
        toml::from_str(&text).with_context(|| format!("{} is invalid", path.display()))
    }

    pub fn write(&self, root: &Path) -> Result<()> {
        let path = root.join(TIMES);
        let tables = toml::to_string(self).context("the scenario times do not serialize")?;
        fs::write(&path, format!("{HEADER}\n{tables}"))
            .with_context(|| format!("cannot write {}", path.display()))
    }

    /// The times of `suite`'s scenarios as the scenario runner reads them: one JSON object of
    /// seconds by scenario id.
    pub fn of(&self, suite: Suite) -> Result<String> {
        let none = BTreeMap::new();
        Ok(serde_json::to_string(
            self.0.get(suite.name()).unwrap_or(&none),
        )?)
    }

    /// Replaces `suite`'s times with those its whole `run` measured: each scenario's mean passing
    /// attempt, rounded to a second. A scenario that never passed keeps its time, and one the run
    /// did not report, which the suite no longer registers, loses it.
    pub fn record(&mut self, suite: Suite, run: &TestRun) -> Result<()> {
        let times = self.0.entry(suite.name().to_owned()).or_default();
        let known = std::mem::take(times);
        for case in &run.cases {
            let passed: Vec<i64> = case
                .attempts
                .iter()
                .filter(|attempt| matches!(attempt.outcome, Outcome::Passed))
                .map(|attempt| attempt.duration_millis)
                .collect();
            let seconds = if passed.is_empty() {
                match known.get(&case.id) {
                    Some(seconds) => *seconds,
                    None => continue,
                }
            } else {
                let mean = passed.iter().sum::<i64>() / i64::try_from(passed.len())?;
                u32::try_from((mean + 500) / 1000)
                    .with_context(|| format!("{} passed in {mean} ms", case.id))?
            };
            times.insert(case.id.clone(), seconds);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::results::{Attempt, TestCase};
    use crate::test_support::{TempRoot, failed};

    fn times(suites: &[(&str, &[(&str, u32)])]) -> ScenarioTimes {
        ScenarioTimes(
            suites
                .iter()
                .map(|(suite, cases)| {
                    let cases = cases
                        .iter()
                        .map(|(id, seconds)| ((*id).to_owned(), *seconds))
                        .collect();
                    ((*suite).to_owned(), cases)
                })
                .collect(),
        )
    }

    /// The case `id` whose attempts ended in these outcomes and took these milliseconds.
    fn case(id: &str, attempts: &[(Outcome, i64)]) -> TestCase {
        TestCase {
            id: id.to_owned(),
            attempts: attempts
                .iter()
                .map(|(outcome, millis)| Attempt {
                    outcome: outcome.clone(),
                    duration_millis: *millis,
                    ..Attempt::default()
                })
                .collect(),
            ..TestCase::default()
        }
    }

    #[test]
    fn a_whole_run_replaces_its_suites_times_in_the_file() {
        let root = TempRoot::new();
        root.dir("panel/integration_test");
        times(&[
            ("panel", &[("[AUTH-1] signs out", 5)]),
            (
                "panel-web",
                &[
                    ("[AUTH-1] signs out", 10),
                    ("[CONN-1] reconnects", 20),
                    ("[GONE-1] was renamed", 30),
                ],
            ),
        ])
        .write(&root.ctx.root)
        .unwrap();
        let run = TestRun {
            cases: vec![
                case(
                    "[AUTH-1] signs out",
                    &[(Outcome::Passed, 12_400), (Outcome::Passed, 13_600)],
                ),
                case("[CONN-1] reconnects", &[(failed("boom"), 300_000)]),
                case(
                    "[ORG-1] lists",
                    &[(failed("boom"), 1_000), (Outcome::Passed, 6_600)],
                ),
            ],
            ..TestRun::default()
        };

        let mut recorded = ScenarioTimes::load(&root.ctx.root).unwrap();
        recorded.record(Suite::PanelWeb, &run).unwrap();
        recorded.write(&root.ctx.root).unwrap();

        assert_eq!(
            ScenarioTimes::load(&root.ctx.root).unwrap(),
            times(&[
                ("panel", &[("[AUTH-1] signs out", 5)]),
                (
                    "panel-web",
                    &[
                        ("[AUTH-1] signs out", 13),
                        ("[CONN-1] reconnects", 20),
                        ("[ORG-1] lists", 7),
                    ],
                ),
            ])
        );
    }

    /// The scenario runner reads one JSON object of seconds by id, so a suite without times
    /// splits by equal weights.
    #[test]
    fn a_suite_s_drive_reads_only_its_own_times() {
        let times = times(&[
            ("panel", &[("[AUTH-1] signs out", 5)]),
            ("panel-web", &[("[AUTH-1] signs out", 10)]),
        ]);
        assert_eq!(
            times.of(Suite::PanelWeb).unwrap(),
            r#"{"[AUTH-1] signs out":10}"#
        );
        assert_eq!(times.of(Suite::Full).unwrap(), "{}");
    }

    /// Every shard of a CI run reads this file, so one it cannot read fails every shard.
    #[test]
    fn the_committed_times_read() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
        assert!(ScenarioTimes::load(root).is_ok());
    }
}
