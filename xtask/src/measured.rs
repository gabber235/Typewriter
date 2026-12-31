//! What each test of a run did and how long it took, in one shape for Gradle's JUnit XML and
//! Flutter's JSON report, with every test named the way the short list names it ([`TestId`]).

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::time::SystemTime;

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::Context;
use crate::gradle::Projects;
use crate::junit;
use crate::results::{self, Outcome, Quarantine, TestRun, Verdict};
use crate::short_list::TestId;

/// One test that ran.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Ran {
    pub test: TestId,
    pub millis: u64,
    /// None when it passed.
    pub failure: Option<Broken>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Broken {
    pub message: String,
    /// Whether a check the test makes failed, and not a time limit or something it called.
    pub own_check: bool,
}

/// The Gradle tests whose reports were written since `since`, and those of the tasks `unchanged` names
/// (`:realm:testGroup1`), whose reports are older.
pub fn kotlin(ctx: &Context, since: SystemTime, unchanged: &[&str]) -> Result<Vec<Ran>> {
    let services = ctx.root.join("services");
    let projects = Projects::load(ctx)?;
    let mut reports: BTreeSet<PathBuf> = junit::reports(&services, since)?.into_iter().collect();
    for task in unchanged {
        if let Some((project, task)) = task.rsplit_once(':')
            && let Some(folder) = projects.folder(project)
        {
            let results = services.join(folder).join("build/test-results").join(task);
            reports.extend(junit::reports(&results, SystemTime::UNIX_EPOCH)?);
        }
    }
    let mut ran = Vec::new();
    for report in reports {
        let folder = folder_of(&services, &report)
            .with_context(|| format!("{} is in no Gradle project", report.display()))?;
        let project = projects.at(&folder)?;
        for case in junit::cases(&report)? {
            // testBalloon puts `suite_` before the class.
            let class = case.class.strip_prefix("suite_").unwrap_or(&case.class);
            ran.push(Ran {
                test: TestId {
                    unit: format!("{project} {class}"),
                    name: case.name,
                },
                millis: case.millis,
                failure: case.failure.map(|thrown| Broken {
                    own_check: thrown.kind.as_deref().is_some_and(is_own_check),
                    message: thrown.message,
                }),
            });
        }
    }
    ran.sort_by(|a, b| a.test.cmp(&b.test));
    Ok(ran)
}

/// The folder of the project that wrote `report`, relative to `services`: what comes before `build`.
fn folder_of(services: &Path, report: &Path) -> Option<String> {
    let inner = report.strip_prefix(services).ok()?;
    let folders: Vec<&str> = inner
        .iter()
        .map_while(|part| part.to_str().filter(|part| *part != "build"))
        .collect();
    (!folders.is_empty()).then(|| folders.join("/"))
}

/// Whether the class `thrown` is what a failed check throws.
fn is_own_check(thrown: &str) -> bool {
    thrown.contains("Assertion") && !thrown.contains("Timeout")
}

/// The tests in a report of `flutter test --file-reporter json:<file>` that ran in `package`, a folder
/// relative to the repository root.
pub fn flutter(root: &Path, package: &str, report: &str) -> Result<Vec<Ran>> {
    let mut files: HashMap<u64, String> = HashMap::new();
    let mut started: BTreeMap<u64, (TestId, u64)> = BTreeMap::new();
    let mut broken: HashMap<u64, Broken> = HashMap::new();
    let mut ran = Vec::new();
    for line in report.lines().filter(|line| line.starts_with('{')) {
        let event: Value = serde_json::from_str(line).context("the Flutter report is no JSON")?;
        let number = |value: &Value| value.as_u64().unwrap_or(0);
        let text = |value: &Value| value.as_str().unwrap_or("").to_owned();
        match event["type"].as_str() {
            Some("suite") => {
                let path = text(&event["suite"]["path"]);
                let path = Path::new(&path);
                let inner = path
                    .strip_prefix(root)
                    .unwrap_or(path)
                    .display()
                    .to_string();
                let file = if path.is_absolute() {
                    inner
                } else {
                    format!("{package}/{inner}")
                };
                files.insert(number(&event["suite"]["id"]), file);
            }
            Some("testStart") => {
                let test = &event["test"];
                if let Some(file) = files.get(&number(&test["suiteID"])) {
                    let id = TestId {
                        unit: file.clone(),
                        name: text(&test["name"]),
                    };
                    started.insert(number(&test["id"]), (id, number(&event["time"])));
                }
            }
            Some("error") => {
                let message = text(&event["error"]);
                broken
                    .entry(number(&event["testID"]))
                    .or_insert_with(|| Broken {
                        // Flutter reports a failed `expect` of a widget test as an exception it caught.
                        own_check: event["isFailure"] == true
                            || message.contains("TestFailure was thrown"),
                        message,
                    });
            }
            Some("testDone") => {
                let id = number(&event["testID"]);
                let Some((test, at)) = started.remove(&id) else {
                    continue;
                };
                let failure = broken.remove(&id);
                // A hidden test loads its file; it is only worth a word when that failed.
                if event["skipped"] == true || (event["hidden"] == true && failure.is_none()) {
                    continue;
                }
                ran.push(Ran {
                    test,
                    millis: number(&event["time"]).saturating_sub(at),
                    failure,
                });
            }
            _ => {}
        }
    }
    // What started and never ended was still running when Flutter stopped.
    ran.extend(started.into_values().map(|(test, _)| Ran {
        test,
        millis: 0,
        failure: Some(Broken {
            message: "it never finished".to_owned(),
            own_check: false,
        }),
    }));
    ran.sort_by(|a, b| a.test.cmp(&b.test));
    Ok(ran)
}

/// The cases of an end to end or component suite's own results. A case that failed and then passed when it
/// ran again failed, as it does before a merge.
pub fn suite(name: &str, run: &TestRun) -> Result<Vec<Ran>> {
    let nobody = Quarantine::default();
    let mut ran = Vec::new();
    for case in &run.cases {
        let passed = matches!(results::verdict(run, case, &nobody)?, Verdict::Passed);
        let message = case.attempts.iter().find_map(|it| match &it.outcome {
            Outcome::Failed(failure) => Some(failure.message.clone()),
            _ => None,
        });
        let millis = case
            .attempts
            .iter()
            .map(|it| it.duration_millis)
            .sum::<i64>();
        ran.push(Ran {
            test: TestId {
                unit: name.to_owned(),
                name: case.id.clone(),
            },
            millis: u64::try_from(millis).unwrap_or(0),
            failure: (!passed).then(|| Broken {
                message: message.unwrap_or_else(|| "it did not finish".to_owned()),
                own_check: false,
            }),
        });
    }
    Ok(ran)
}

/// What `text` says before `mark`, or all of it.
fn until<'a>(text: &'a str, mark: &str) -> &'a str {
    text.split_once(mark).map_or(text, |(before, _)| before)
}

/// The tests that failed in the log of a `cargo test` step, with what each printed.
pub fn cargo_failures(step: &str, log: &str) -> Vec<Ran> {
    log.lines()
        .filter_map(|line| line.strip_prefix("test ")?.strip_suffix(" ... FAILED"))
        .map(|test| {
            let message = log
                .split_once(&format!("---- {test} stdout ----\n"))
                .map_or("", |(_, printed)| printed);
            let message = until(until(message, "\n---- "), "\nfailures:\n");
            Ran {
                test: TestId {
                    unit: step.to_owned(),
                    name: test.to_owned(),
                },
                millis: 0,
                failure: Some(Broken {
                    message: message.trim().to_owned(),
                    own_check: true,
                }),
            }
        })
        .collect()
}

/// The Gradle tasks that failed in `log` and run no tests, such as a lint.
pub fn failed_gradle_tasks(log: &str) -> Vec<String> {
    log.lines()
        .filter_map(|line| line.strip_prefix("> Task ")?.strip_suffix(" FAILED"))
        .filter(|task| {
            let name = task.rsplit(':').next().unwrap_or(task);
            name != "test" && !name.starts_with("testGroup")
        })
        .map(str::to_owned)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::TempRoot;

    /// The name, the time and what failed it, with whether that was a check of its own.
    type Told<'a> = (String, u64, Option<(&'a str, bool)>);

    fn told(ran: &[Ran]) -> Vec<Told<'_>> {
        ran.iter()
            .map(|it| {
                (
                    it.test.to_string(),
                    it.millis,
                    it.failure
                        .as_ref()
                        .map(|failure| (failure.message.as_str(), failure.own_check)),
                )
            })
            .collect()
    }

    #[test]
    fn a_gradle_test_is_named_by_its_project_and_class_and_says_what_failed_it() {
        let root = TempRoot::new();
        root.write(
            "services/settings.gradle.kts",
            "includeProject(\"realm\", \"runtime/realm\")\n",
        );
        root.write(
            "services/runtime/realm/build/test-results/test/TEST-suite_a.OwnersTest.xml",
            "<testsuite><testcase name=\"keeps it\" classname=\"suite_a.OwnersTest\" time=\"0.25\"/>\
             <testcase name=\"checks\" classname=\"suite_a.OwnersTest\" time=\"1\">\
             <failure message=\"expected 1\" type=\"org.opentest4j.AssertionFailedError\"/></testcase>\
             <testcase name=\"waits\" classname=\"suite_a.OwnersTest\" time=\"5\">\
             <failure message=\"Timed out\" type=\"kotlinx.coroutines.TimeoutCancellationException\"/></testcase>\
             </testsuite>",
        );
        let ran = kotlin(&root.ctx, SystemTime::UNIX_EPOCH, &[]).unwrap();
        assert_eq!(
            told(&ran),
            [
                (
                    ":realm a.OwnersTest > checks".to_owned(),
                    1000,
                    Some(("expected 1", true))
                ),
                (":realm a.OwnersTest > keeps it".to_owned(), 250, None),
                (
                    ":realm a.OwnersTest > waits".to_owned(),
                    5000,
                    Some(("Timed out", false))
                ),
            ]
        );
    }

    #[test]
    fn a_flutter_test_is_named_by_its_file_and_a_file_that_does_not_load_fails() {
        let report = r#"
{"suite":{"id":0,"path":"/repo/panel/test/a_test.dart"},"type":"suite","time":0}
{"test":{"id":1,"name":"loading /repo/panel/test/a_test.dart","suiteID":0},"type":"testStart","time":1}
{"testID":1,"result":"success","skipped":false,"hidden":true,"type":"testDone","time":900}
{"test":{"id":2,"name":"opens","suiteID":0},"type":"testStart","time":1000}
{"testID":2,"result":"success","skipped":false,"hidden":false,"type":"testDone","time":1040}
{"test":{"id":3,"name":"closes","suiteID":0},"type":"testStart","time":1050}
{"testID":3,"error":"Expected: true","stackTrace":"","isFailure":true,"type":"error","time":1100}
{"testID":3,"result":"failure","skipped":false,"hidden":false,"type":"testDone","time":1150}
{"suite":{"id":4,"path":"test/b_test.dart"},"type":"suite","time":0}
{"test":{"id":5,"name":"loading test/b_test.dart","suiteID":4},"type":"testStart","time":1}
{"testID":5,"error":"does not compile","stackTrace":"","isFailure":false,"type":"error","time":5}
{"testID":5,"result":"error","skipped":false,"hidden":true,"type":"testDone","time":6}
{"test":{"id":6,"name":"hangs","suiteID":0},"type":"testStart","time":1200}
"#;
        let ran = flutter(Path::new("/repo"), "panel", report).unwrap();
        assert_eq!(
            told(&ran),
            [
                (
                    "panel/test/a_test.dart > closes".to_owned(),
                    100,
                    Some(("Expected: true", true))
                ),
                (
                    "panel/test/a_test.dart > hangs".to_owned(),
                    0,
                    Some(("it never finished", false))
                ),
                ("panel/test/a_test.dart > opens".to_owned(), 40, None),
                (
                    "panel/test/b_test.dart > loading test/b_test.dart".to_owned(),
                    5,
                    Some(("does not compile", false))
                ),
            ]
        );
    }

    #[test]
    fn a_cargo_log_names_each_failed_test_with_its_own_words() {
        let log = "test a::one ... ok\ntest a::two ... FAILED\ntest a::three ... FAILED\n\nfailures:\n\n\
                   ---- a::two stdout ----\nleft: 1\n\n---- a::three stdout ----\nno\n\n\nfailures:\n    a::two\n";
        let ran = cargo_failures("backend:test", log);
        assert_eq!(
            told(&ran),
            [
                (
                    "backend:test > a::two".to_owned(),
                    0,
                    Some(("left: 1", true))
                ),
                ("backend:test > a::three".to_owned(), 0, Some(("no", true))),
            ]
        );
    }

    #[test]
    fn a_failed_lint_is_told_apart_from_failed_tests() {
        let log = "> Task :realm:testGroup2 FAILED\n> Task :realm:test FAILED\n> Task :realm:compileKotlin\n\
                   > Task :realm:ktlintMainSourceSetCheck FAILED\n";
        assert_eq!(
            failed_gradle_tasks(log),
            [":realm:ktlintMainSourceSetCheck"]
        );
    }
}
