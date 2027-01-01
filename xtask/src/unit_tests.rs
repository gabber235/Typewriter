//! Runs units of a part with its own tool, reads what every test did and judges it. What the short
//! list, the night, its search for a guilty merge and the runs in spare time share.

use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::{Read, Write as _};
use std::os::unix::fs::FileExt as _;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitStatus};
use std::time::SystemTime;

use anyhow::{Context as _, Result, bail};

use crate::measured::{self, Ran};
use crate::results::Quarantine;
use crate::short_list::rules::TestRules;
use crate::short_list::{Part, TestId};
use crate::{CommandExt as _, Context, display, generate, graph, panel, ready};

/// How much of its search a test does.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cases {
    /// Quick enough for the short list.
    Short,
    /// The night: long random searches and the long cases.
    Full,
}

impl Cases {
    fn name(self) -> &'static str {
        match self {
            Self::Short => "short",
            Self::Full => "full",
        }
    }
}

pub struct Request<'a> {
    pub part: Part,
    /// Every unit of the part when empty.
    pub units: &'a BTreeSet<String>,
    pub cases: Cases,
    /// The folder the lines each unit runs are written to.
    pub record: Option<&'a Path>,
    /// Repeats the random search of an earlier run.
    pub seed: Option<&'a str>,
}

/// What a run found.
#[derive(Debug, Default)]
pub struct Report {
    pub ran: Vec<Ran>,
    /// Why the tool failed when that was not a failing test, or [`Self::missing`].
    pub trouble: Option<String>,
    /// The units it was asked for and did not run.
    pub missing: Option<String>,
}

/// Starts a command and waits for it. A step's process is stopped with its group, so it runs a tool in
/// that group; any other caller gives the tool a group of its own.
pub type Launch<'a> = &'a dyn Fn(&mut Command) -> Result<ExitStatus>;

/// Runs the tool in this process's own group.
pub fn in_this_group(command: &mut Command) -> Result<ExitStatus> {
    command
        .status()
        .with_context(|| format!("cannot start {}", display(command)))
}

/// Runs what `request` asks for, for a caller that holds the heavy turn and brought the sources of the
/// part up to date. What single units read beyond them it generates itself, so none runs on what an
/// earlier change left.
pub fn run(ctx: &Context, request: &Request, log: &File, launch: Launch) -> Result<Report> {
    let every = match request.units.is_empty() {
        true => ready::known_units(ctx, request.part)?,
        false => BTreeSet::new(),
    };
    let units = request.units.iter().chain(&every).map(String::as_str);
    generate::step(ctx, Some(log), &graph::sources_of_units(units))?;
    let since = SystemTime::now();
    let start = log.metadata()?.len();
    let mut commands = commands(ctx, request)?;
    let mut trouble = None;
    let mut ran = Vec::new();
    for Tool {
        command, report, ..
    } in &mut commands
    {
        writeln!(&*log, "$ {}", display(command))?;
        let status = launch(command.log_output(Some(log))?)?;
        if !status.success() {
            trouble.get_or_insert_with(|| format!("{} {status}", display(command)));
        }
        if let Some((package, file)) = report {
            match fs::read_to_string(&*file) {
                Ok(text) => ran.extend(measured::flutter(&ctx.root, package, &text)?),
                // It stopped before its first test, which the units that did not run say.
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
                Err(error) => {
                    return Err(error).with_context(|| format!("cannot read {}", file.display()));
                }
            }
        }
    }
    if request.part == Part::Kotlin {
        let mut said = Vec::new();
        ReadFrom(log, start)
            .read_to_end(&mut said)
            .context("cannot read what Gradle said; the log is not open for reading")?;
        ran = measured::kotlin(
            ctx,
            since,
            &unchanged_tasks(&String::from_utf8_lossy(&said)),
        )?;
    }
    let missing: Vec<&str> = missing(request.units, &ran)
        .into_iter()
        .chain(missing(&every, &ran))
        .collect();
    let missing = missing
        .first()
        .map(|first| format!("no test ran in {first}{}", and_more(missing.len() - 1)));
    let failed = ran.iter().any(|it| it.failure.is_some());
    let trouble = match (trouble, &missing) {
        // The tool only said that a test failed, which the tests say better.
        (Some(_), None) if failed => None,
        (Some(tool), Some(missing)) => Some(format!("{tool}: {missing}")),
        (tool, missing) => tool.or_else(|| missing.clone()),
    };
    Ok(Report {
        ran,
        trouble,
        missing,
    })
}

/// The tasks Gradle did not repeat since their files are the same. Their earlier reports hold for this run,
/// and no other old report does.
fn unchanged_tasks(said: &str) -> Vec<&str> {
    said.lines()
        .filter_map(|line| {
            let task = line.trim().strip_prefix("> Task ")?;
            task.strip_suffix(" UP-TO-DATE")
                .or_else(|| task.strip_suffix(" FROM-CACHE"))
        })
        .collect()
}

/// A log from a place on, without moving where the next line is written.
struct ReadFrom<'a>(&'a File, u64);

impl Read for ReadFrom<'_> {
    fn read(&mut self, buffer: &mut [u8]) -> std::io::Result<usize> {
        let read = self.0.read_at(buffer, self.1)?;
        self.1 += read as u64;
        Ok(read)
    }
}

/// A new log that [`run`] can also read.
pub fn log(path: &Path) -> Result<File> {
    File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(true)
        .open(path)
        .with_context(|| format!("cannot create {}", path.display()))
}

fn missing<'a>(units: &'a BTreeSet<String>, ran: &[Ran]) -> Vec<&'a str> {
    let known: BTreeSet<&str> = ran.iter().map(|it| it.test.unit.as_str()).collect();
    units
        .iter()
        .map(String::as_str)
        .filter(|unit| !known.contains(unit))
        .collect()
}

fn and_more(more: usize) -> String {
    match more {
        0 => String::new(),
        more => format!(" and {more} more"),
    }
}

/// One invocation, with the package and file of its JSON report when it writes one.
struct Tool {
    command: Command,
    report: Option<(&'static str, PathBuf)>,
}

/// The panel's packages, innermost first, since each folder lies below the last one.
pub const PACKAGES: [&str; 3] = ["panel/testkit", "panel/widgetbook", "panel"];

/// The package that holds the panel file `file`, and the file's path in it.
pub fn package_of(file: &str) -> Option<(&'static str, &str)> {
    PACKAGES.into_iter().find_map(|package| {
        let inner = file.strip_prefix(package)?.strip_prefix('/')?;
        Some((package, inner))
    })
}

fn commands(ctx: &Context, request: &Request) -> Result<Vec<Tool>> {
    let folder = ctx.root.join(".xtask/tests");
    fs::create_dir_all(&folder).with_context(|| format!("cannot create {}", folder.display()))?;
    match request.part {
        Part::Kotlin => {
            let mut arguments = vec![
                "--continue".to_owned(),
                format!("-Ptypewriter.cases={}", request.cases.name()),
            ];
            if let Some(record) = request.record {
                arguments.push(format!("-Ptypewriter.record={}", record.display()));
            }
            if let Some(seed) = request.seed {
                arguments.push(format!("-Ptypewriter.seed={seed}"));
            }
            if request.units.is_empty() {
                // The lints and the packaging too: only the night runs everything.
                arguments.push("check".to_owned());
            } else {
                arguments.extend(gradle_tests(ctx, request.units)?);
            }
            let arguments: Vec<&str> = arguments.iter().map(String::as_str).collect();
            Ok(vec![Tool {
                command: ctx.tool("services", "./gradlew", &arguments),
                report: None,
            }])
        }
        Part::Panel => {
            let every = match request.units.is_empty() {
                true => ready::known_units(ctx, Part::Panel)?,
                false => BTreeSet::new(),
            };
            let mut packages: BTreeMap<&'static str, Vec<&str>> = BTreeMap::new();
            for unit in request.units.iter().chain(&every) {
                let (package, file) =
                    package_of(unit).with_context(|| format!("{unit} is no panel test file"))?;
                packages.entry(package).or_default().push(file);
            }
            packages
                .into_iter()
                .map(|(package, files)| {
                    let report = folder.join(format!("{}.json", package.replace('/', "-")));
                    let _ = fs::remove_file(&report);
                    let mut command = match request.record {
                        Some(record) => recorder(ctx, package, record)?,
                        None => flutter_test(ctx, package),
                    };
                    command
                        .arg(panel::test_concurrency(&files))
                        .arg(format!("--file-reporter=json:{}", report.display()))
                        .arg(format!(
                            "--dart-define=TYPEWRITER_CASES={}",
                            request.cases.name()
                        ));
                    if let Some(seed) = request.seed {
                        command.arg(format!("--dart-define=TYPEWRITER_SEED={seed}"));
                    }
                    command.args(files);
                    Ok(Tool {
                        command,
                        report: Some((package, report)),
                    })
                })
                .collect()
        }
    }
}

/// The Gradle arguments that run just the Kotlin `units`, whose list they name. Unlike `--tests` they also
/// reach the projects of an included build.
pub fn gradle_tests(ctx: &Context, units: &BTreeSet<String>) -> Result<Vec<String>> {
    let mut projects = BTreeSet::new();
    let mut wanted = String::new();
    for unit in units {
        let Some((project, class)) = unit.split_once(' ') else {
            bail!("{unit:?} is no Kotlin unit, which is `<gradle project> <class>`");
        };
        projects.insert(project);
        wanted.push_str(&format!("{project}\t{class}\n"));
    }
    let folder = ctx.root.join(".xtask/tests");
    fs::create_dir_all(&folder).with_context(|| format!("cannot create {}", folder.display()))?;
    let file = folder.join("kotlin.tsv");
    fs::write(&file, wanted)?;
    Ok(
        std::iter::once(format!("-Ptypewriter.tests={}", file.display()))
            .chain(projects.iter().map(|project| format!("{project}:test")))
            .collect(),
    )
}

/// `flutter test` in `package`, starting from what any worktree compiled before.
pub fn flutter_test(ctx: &Context, package: &str) -> Command {
    let mut command = ctx.tool(package, "flutter", &["test"]);
    let compiler = ctx.root.join("panel/tool/shared_compiler.dart");
    // A commit from before it, which the night can visit, has none.
    if compiler.is_file() {
        command.arg(format!(
            "--frontend-server-starter-path={}",
            compiler.display()
        ));
    }
    command
}

/// `flutter test` through the program that also writes which lines each file runs. It uses Flutter's own
/// packages, so it runs with their configuration.
fn recorder(ctx: &Context, package: &str, record: &Path) -> Result<Command> {
    let flutter = std::env::var("FLUTTER_ROOT")
        .context("FLUTTER_ROOT is not set; is the devenv shell active?")?;
    let packages =
        format!("--packages={flutter}/packages/flutter_tools/.dart_tool/package_config.json");
    let script = ctx.root.join("panel/tool/record_lines.dart");
    let mut command = ctx.tool(package, "dart", &[&packages]);
    command.arg(script).arg("--out").arg(record);
    Ok(command)
}

/// Fails for the first test that gates, or for what kept tests from running, after writing every
/// failure to `log`. A core test must have run by its name, so renaming one is noticed.
pub fn judge(
    part: Part,
    report: &Report,
    quarantine: &Quarantine,
    rules: &TestRules,
    log: &mut dyn std::io::Write,
) -> Result<()> {
    let (held, gating): (Vec<&Ran>, Vec<&Ran>) = report
        .ran
        .iter()
        .filter(|it| it.failure.is_some())
        .partition(|it| quarantine.holds(&it.test));
    for ran in &held {
        writeln!(log, "held in quarantine, does not block: {}", ran.test)?;
    }
    for ran in &gating {
        writeln!(log, "FAILED {}", describe(ran))?;
    }
    if let Some(first) = gating.first() {
        bail!("{}{}", describe(first), and_more(gating.len() - 1));
    }
    if let Some(trouble) = &report.trouble {
        bail!("{trouble}");
    }
    let units: BTreeSet<&str> = report.ran.iter().map(|it| it.test.unit.as_str()).collect();
    let tests: BTreeSet<&TestId> = report.ran.iter().map(|it| &it.test).collect();
    if let Some(gone) = rules
        .core_tests(part)
        .into_iter()
        .find(|core| units.contains(core.unit.as_str()) && !tests.contains(core))
    {
        bail!(
            "the core test {gone} did not run. It proves a promise in harness/test-rules.toml; stop \
             and ask the user before renaming or removing it"
        );
    }
    Ok(())
}

/// The test and the first lines of why it failed.
fn describe(ran: &Ran) -> String {
    let message = ran.failure.as_ref().map_or("", |it| it.message.as_str());
    let lines: Vec<&str> = message
        .lines()
        .filter(|line| !line.trim().is_empty())
        .take(6)
        .collect();
    format!("{}\n    {}", ran.test, lines.join("\n    "))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::measured::Broken;
    use crate::short_list::rules::tests::with_core;
    use crate::test_support::{TempRoot, fake_gradlew};

    fn units<const N: usize>(units: [&str; N]) -> BTreeSet<String> {
        units.map(str::to_owned).into()
    }

    fn request(part: Part, units: &BTreeSet<String>) -> Request<'_> {
        Request {
            part,
            units,
            cases: Cases::Short,
            record: None,
            seed: None,
        }
    }

    fn lines(root: &TempRoot, request: &Request) -> Vec<String> {
        commands(&root.ctx, request)
            .unwrap()
            .iter()
            .map(|tool| {
                display(&tool.command).replace(&root.path("").display().to_string(), "/repo/")
            })
            .collect()
    }

    #[test]
    fn an_old_report_counts_only_when_gradle_says_its_task_is_unchanged() {
        let root = TempRoot::new();
        root.write(
            "services/settings.gradle.kts",
            "includeProject(\"realm\", \"runtime/realm\")\n",
        );
        let report = |task: &str, class: &str| {
            root.write(
                &format!("services/{task}/TEST-suite_{class}.xml"),
                &format!(
                    "<testsuite><testcase name=\"works\" classname=\"suite_{class}\" time=\"1\"/></testsuite>"
                ),
            );
        };
        report("runtime/realm/build/test-results/testGroup1", "a.Same");
        // Of a task that is no longer part of the run, and of a project only another command includes.
        report("runtime/realm/build/test-results/test", "a.Gone");
        report("testing/oldest-paper/build/test-results/test", "a.Paper");
        fake_gradlew(
            &root,
            "sleep 0.1; mkdir -p runtime/realm/build/test-results/testGroup2
             cd runtime/realm/build/test-results
             sed s/a.Same/a.New/g testGroup1/*.xml > testGroup2/TEST-suite_a.New.xml
             echo '> Task :realm:testGroup1 UP-TO-DATE'; echo '> Task :realm:testGroup2'",
        );
        // Written before the run, as those of an earlier one are.
        std::thread::sleep(std::time::Duration::from_millis(50));

        let units = units([":realm a.Same", ":realm a.New", ":realm a.Gone"]);
        let log = log(&root.path("log")).unwrap();
        let report = run(
            &root.ctx,
            &request(Part::Kotlin, &units),
            &log,
            &in_this_group,
        )
        .unwrap();
        let ran: Vec<&str> = report.ran.iter().map(|it| it.test.unit.as_str()).collect();
        assert_eq!(ran, [":realm a.New", ":realm a.Same"]);
        assert_eq!(
            report.missing.as_deref(),
            Some("no test ran in :realm a.Gone")
        );
    }

    #[test]
    fn a_unit_whose_own_sources_cannot_be_generated_does_not_run() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        let units = units([":realm com.typewritermc.realm.edit.PanelCreationCommitTest"]);
        let log = log(&root.path("log")).unwrap();
        // Nothing here can generate them, and the test would pass on the ones of an earlier run.
        let refused = run(&root.ctx, &request(Part::Kotlin, &units), &log, &|_| {
            panic!("it ran on fixtures nobody brought up to date")
        });
        assert!(refused.is_err());
    }

    #[test]
    fn a_run_of_everything_generates_what_single_units_read() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(
            "services/settings.gradle.kts",
            "includeProject(\"realm\", \"runtime/realm\")\n",
        );
        root.write(
            "services/runtime/realm/src/test/kotlin/PanelCreationCommitTest.kt",
            "package com.typewritermc.realm.edit\n\nval PanelCreationCommitTest by testSuite {}\n",
        );
        let log = log(&root.path("log")).unwrap();
        // Nothing here can generate them, so a run that asked for them stops before Gradle.
        let refused = run(
            &root.ctx,
            &request(Part::Kotlin, &BTreeSet::new()),
            &log,
            &|_| panic!("it ran on fixtures nobody brought up to date"),
        );
        assert!(refused.is_err());
    }

    #[test]
    fn kotlin_units_go_to_one_gradle_run_through_a_file() {
        let root = TempRoot::new();
        let units = units([":basic a.B", ":realm a.C", ":realm a.D"]);
        assert_eq!(
            lines(&root, &request(Part::Kotlin, &units)),
            ["./gradlew --continue -Ptypewriter.cases=short \
              -Ptypewriter.tests=/repo/.xtask/tests/kotlin.tsv :basic:test :realm:test"]
        );
        assert_eq!(
            fs::read_to_string(root.path(".xtask/tests/kotlin.tsv")).unwrap(),
            ":basic\ta.B\n:realm\ta.C\n:realm\ta.D\n"
        );
    }

    #[test]
    fn panel_files_run_in_the_package_that_holds_them() {
        let root = TempRoot::new();
        let units = units([
            "panel/test/a_test.dart",
            "panel/widgetbook/test/b_test.dart",
        ]);
        assert_eq!(
            lines(&root, &request(Part::Panel, &units)),
            [
                "flutter test --concurrency=4 --file-reporter=json:/repo/.xtask/tests/panel.json \
                 --dart-define=TYPEWRITER_CASES=short test/a_test.dart",
                "flutter test --concurrency=4 \
                 --file-reporter=json:/repo/.xtask/tests/panel-widgetbook.json \
                 --dart-define=TYPEWRITER_CASES=short test/b_test.dart",
            ]
        );
    }

    fn run_script(script: &'static str) -> Report {
        run_in(&TempRoot::new(), &units(["panel/test/a_test.dart"]), script)
    }

    /// Runs `script` in place of Flutter, with the report's path as its argument.
    fn run_in(root: &TempRoot, units: &BTreeSet<String>, script: &'static str) -> Report {
        let log = File::create(root.dir("logs").join("log")).unwrap();
        run(&root.ctx, &request(Part::Panel, units), &log, &|_| {
            let mut stand_in = Command::new("sh");
            stand_in
                .args(["-c", script, "sh"])
                .arg(root.path(".xtask/tests/panel.json"));
            in_this_group(&mut stand_in)
        })
        .unwrap()
    }

    const PASSES: &str = r#"cat > "$1" <<'END'
{"suite":{"id":0,"path":"test/a_test.dart"},"type":"suite"}
{"test":{"id":2,"name":"opens","suiteID":0},"type":"testStart","time":1}
{"testID":2,"result":"success","skipped":false,"hidden":false,"type":"testDone","time":2}
END"#;
    const FAILS: &str = r#"cat > "$1" <<'END'
{"suite":{"id":0,"path":"test/a_test.dart"},"type":"suite"}
{"test":{"id":2,"name":"opens","suiteID":0},"type":"testStart","time":1}
{"testID":2,"error":"no","stackTrace":"","isFailure":true,"type":"error","time":2}
{"testID":2,"result":"failure","skipped":false,"hidden":false,"type":"testDone","time":2}
END
exit 1"#;

    #[test]
    fn a_tool_that_fails_without_a_failing_test_or_skips_a_unit_is_trouble() {
        assert_eq!(run_script(PASSES).trouble, None);
        assert!(
            run_script("exit 7")
                .trouble
                .unwrap()
                .contains("exit status: 7")
        );
        assert_eq!(
            run_script("true").trouble.unwrap(),
            "no test ran in panel/test/a_test.dart"
        );
    }

    /// The process of one file can die while a test of another one fails.
    #[test]
    fn a_run_of_everything_names_the_files_that_never_ran_beside_a_failure() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write("panel/test/a_test.dart", "");
        root.write("panel/test/b_test.dart", "");
        let report = run_in(&root, &BTreeSet::new(), FAILS);
        assert!(report.ran[0].failure.is_some());
        let missing = "no test ran in panel/test/b_test.dart";
        assert_eq!(report.missing.as_deref(), Some(missing));
        assert!(report.trouble.unwrap().contains(missing));
    }

    fn ran(test: &str, failure: Option<&str>) -> Ran {
        Ran {
            test: TestId::try_from(test.to_owned()).unwrap(),
            millis: 1,
            failure: failure.map(|message| Broken {
                message: message.to_owned(),
                own_check: true,
            }),
        }
    }

    fn judged(ran: Vec<Ran>, trouble: Option<&str>) -> Result<(), String> {
        let rules = with_core(
            "[[core]]\npart = \"kotlin\"\npromise = \"p\"\nhurts = \"h\"\ntests = [\":a A > core\"]\n",
        )
        .unwrap();
        let quarantine: Quarantine =
            toml::from_str("[[case]]\nid = \"test/:a B > flaky\"\nreason = \"r\"\n").unwrap();
        let report = Report {
            ran,
            trouble: trouble.map(str::to_owned),
            missing: None,
        };
        judge(Part::Kotlin, &report, &quarantine, &rules, &mut Vec::new())
            .map_err(|error| error.to_string())
    }

    #[test]
    fn a_failure_blocks_unless_the_quarantine_holds_it() {
        assert_eq!(judged(vec![ran(":a B > flaky", Some("no"))], None), Ok(()));
        let blocked = judged(
            vec![
                ran(":a B > flaky", Some("no")),
                ran(":a B > sure", Some("expected 1\n\nbut was 2")),
            ],
            None,
        );
        assert_eq!(
            blocked.unwrap_err(),
            ":a B > sure\n    expected 1\n    but was 2"
        );
        // Something else went wrong beside the test in quarantine.
        assert_eq!(
            judged(vec![ran(":a B > flaky", Some("no"))], Some("gradle failed")).unwrap_err(),
            "gradle failed"
        );
    }

    #[test]
    fn a_core_test_that_no_longer_runs_blocks() {
        assert_eq!(judged(vec![ran(":a A > core", None)], None), Ok(()));
        let renamed = judged(vec![ran(":a A > renamed", None)], None).unwrap_err();
        assert!(
            renamed.contains("the core test :a A > core did not run"),
            "{renamed}"
        );
    }
}
