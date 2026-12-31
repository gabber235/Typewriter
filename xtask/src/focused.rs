//! `cargo xtask test <file>...`: the tests in a few files, for the loop between an edit and its check.
//! The file decides the tool, the module and the filter, so nobody has to know them. Its result is no
//! proof of a check, which runs every test of an area.

use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::{Instant, SystemTime};

use anyhow::{Context as _, Result, bail, ensure};
use clap::Args;

use crate::graph::{self, Area};
use crate::lock::HeavyTurn;
use crate::process::{self, Group};
use crate::{Context, display, generate, gradle, panel, spare, unit_tests};

#[derive(Args)]
pub struct TestArgs {
    /// The test files, relative to the repository root. A Rust source file stands for the tests in
    /// it, a panel folder for the tests below it.
    #[arg(required_unless_present = "night")]
    files: Vec<String>,
    /// Only the tests whose name contains this text.
    #[arg(long)]
    name: Option<String>,
    /// Repeats what a night found broken, `<date>/<n>` as its message names it, on the files as they are
    /// here.
    #[arg(long, value_name = "DATE/N", conflicts_with_all = ["files", "name"])]
    night: Option<String>,
}

/// The test tool and where it runs; files that share one run together.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
enum Runner {
    /// `flutter test` in this package.
    Flutter(&'static str),
    /// `test` of these Gradle projects, all in one build.
    Gradle,
    /// `cargo test` with these arguments, which name the crate.
    Cargo(Vec<String>),
}

impl Runner {
    /// Named without the files, since the history keeps the name for good, and by tool, since each needs
    /// something else of the machine.
    fn turn(&self) -> &'static str {
        match self {
            Self::Flutter(_) => "test panel",
            Self::Gradle => "test kotlin",
            Self::Cargo(_) => "test rust",
        }
    }

    fn area(&self) -> Area {
        match self {
            Self::Flutter("panel") => Area::PanelApp,
            Self::Flutter(_) => Area::Panel,
            Self::Gradle => Area::Services,
            Self::Cargo(args) if args.iter().any(|arg| arg == XTASK) => Area::Xtask,
            Self::Cargo(_) => Area::Backend,
        }
    }
}

const XTASK: &str = "xtask/Cargo.toml";

/// What one file selects from its runner.
#[derive(Debug, PartialEq, Eq)]
enum Selection {
    /// A path the tool takes.
    Path(String),
    /// The suites of a Gradle project's file.
    Suites {
        project: String,
        suites: Vec<String>,
    },
    /// The tests whose path starts with this, or every test of the crate when it is empty.
    Module(String),
}

pub fn run(ctx: &Context, args: &TestArgs) -> Result<()> {
    if let Some(night) = &args.night {
        return crate::night::repeat::run(ctx, night);
    }
    spare::tell_news(ctx)?;
    process::install_interrupt_handler();
    let mut runs: BTreeMap<Runner, Vec<Selection>> = BTreeMap::new();
    for file in &args.files {
        let file = file.trim_start_matches("./").trim_end_matches('/');
        let (runner, selection) = select(ctx, file)?;
        runs.entry(runner).or_default().push(selection);
    }
    generate::generate(ctx, &sources(&runs))?;

    let logs = ctx.root.join(".xtask/logs");
    fs::create_dir_all(&logs).with_context(|| format!("cannot create {}", logs.display()))?;
    let mut failed = 0;
    let total = runs.len();
    for (runner, selections) in runs {
        let mut lock = HeavyTurn::acquire(runner.turn())?;
        let (cwd, program, arguments) =
            invocation(ctx, &runner, &selections, args.name.as_deref())?;
        let arguments: Vec<&str> = arguments.iter().map(String::as_str).collect();
        let mut command = ctx.tool(&cwd, program, &arguments);
        // Created under the lock, since another run in this worktree writes the same file.
        let log = logs.join("test.log");
        let output = File::create(&log)?;
        command
            .stdin(Stdio::null())
            .stdout(output.try_clone()?)
            .stderr(output);
        let (at, started) = (SystemTime::now(), Instant::now());
        let status = Group::spawn(&mut command)?.wait(None)?;
        let kept = graph::keep_log(&log, at).unwrap_or_else(|| log.clone());
        // Flutter and Gradle fail when nothing matches; Cargo passes without running a test.
        let unmatched = match runner {
            Runner::Cargo(_) if status.success() => unmatched(
                &selections,
                args.name.as_deref(),
                &fs::read_to_string(&kept)?,
            ),
            _ => None,
        };
        lock.record_outcome(status.success() && unmatched.is_none());
        drop(lock);
        let seconds = started.elapsed().as_secs_f32();
        let command = display(&command);
        if let Some(what) = unmatched {
            failed += 1;
            eprintln!("FAILED {seconds:>6.1} s  {command}: no test ran {what}");
        } else if status.success() {
            println!("ok     {seconds:>6.1} s  {command}");
        } else {
            failed += 1;
            eprintln!("FAILED {seconds:>6.1} s  {command}: {status}");
            for line in process::log_tail(&kept, graph::FAILURE_TAIL) {
                eprintln!("  {line}");
            }
            eprintln!("  full log: {}", kept.display());
        }
    }
    ensure!(failed == 0, "{failed} of {total} test runs failed");
    Ok(())
}

/// The generators whose output the `runs` read.
fn sources(runs: &BTreeMap<Runner, Vec<Selection>>) -> Vec<&'static str> {
    let areas: Vec<Area> = runs.keys().map(Runner::area).collect();
    let mut sources = graph::sources(&areas);
    for selections in runs.values() {
        let units = kotlin_units(selections);
        sources.extend(graph::sources_of_units(units.iter().map(String::as_str)));
    }
    sources
}

/// The Kotlin suites `selections` name, as `<gradle project> <class>`.
fn kotlin_units(selections: &[Selection]) -> BTreeSet<String> {
    selections
        .iter()
        .filter_map(|selection| match selection {
            Selection::Suites { project, suites } => Some((project, suites)),
            _ => None,
        })
        .flat_map(|(project, suites)| suites.iter().map(move |suite| format!("{project} {suite}")))
        .collect()
}

fn modules(selections: &[Selection]) -> impl Iterator<Item = &str> {
    selections.iter().filter_map(|selection| match selection {
        Selection::Module(module) => Some(module.as_str()),
        _ => None,
    })
}

/// What a Cargo run was asked for and its `log` names no test of: a file without tests, or a name
/// that no test in the files has.
fn unmatched(selections: &[Selection], name: Option<&str>, log: &str) -> Option<String> {
    let ran: Vec<&str> = log
        .lines()
        .filter_map(|line| line.strip_prefix("test "))
        .collect();
    let missing = |module: &&str| !ran.iter().any(|test| test.starts_with(*module));
    match name {
        Some(name) => modules(selections)
            .all(|module| missing(&module))
            .then(|| format!("with {name:?} in its name")),
        None => modules(selections)
            .find(missing)
            .map(|module| match module {
                "" => "of the crate".to_owned(),
                module => format!("in {}", module.trim_end_matches("::")),
            }),
    }
}

/// The folder, program and arguments that run `selections`.
fn invocation(
    ctx: &Context,
    runner: &Runner,
    selections: &[Selection],
    name: Option<&str>,
) -> Result<(String, &'static str, Vec<String>)> {
    Ok(match runner {
        Runner::Flutter(package) => {
            let files: Vec<_> = selections
                .iter()
                .filter_map(|selection| match selection {
                    Selection::Path(path) => Some(path.as_str()),
                    _ => None,
                })
                .collect();
            let mut arguments = vec!["test".to_owned(), panel::test_concurrency(&files)];
            if let Some(name) = name {
                arguments.extend(["--plain-name".to_owned(), name.to_owned()]);
            }
            arguments.extend(files.into_iter().map(str::to_owned));
            ((*package).to_owned(), "flutter", arguments)
        }
        Runner::Gradle => {
            let mut arguments = vec!["--continue".to_owned()];
            let Some(name) = name else {
                arguments.extend(unit_tests::gradle_tests(ctx, &kotlin_units(selections))?);
                return Ok(("services".to_owned(), "./gradlew", arguments));
            };
            let mut projects: BTreeMap<&str, Vec<&String>> = BTreeMap::new();
            for selection in selections {
                if let Selection::Suites { project, suites } = selection {
                    projects.entry(project).or_default().extend(suites);
                }
            }
            for (project, suites) in projects {
                arguments.push(format!("{project}:test"));
                for suite in suites {
                    // `/` sets the element separator of a testBalloon pattern.
                    arguments.extend(["--tests".to_owned(), format!("/{suite}/*{name}*")]);
                }
            }
            ("services".to_owned(), "./gradlew", arguments)
        }
        Runner::Cargo(crate_arguments) => {
            let mut arguments = vec!["test".to_owned(), "--locked".to_owned()];
            arguments.extend(crate_arguments.iter().cloned());
            arguments.push("--".to_owned());
            // libtest takes any of several filters, so a name replaces the modules, and a whole crate
            // takes none.
            match name {
                Some(name) => arguments.push(name.to_owned()),
                None if modules(selections).any(str::is_empty) => {}
                None => arguments.extend(modules(selections).map(str::to_owned)),
            }
            let cwd = if crate_arguments.iter().any(|arg| arg == XTASK) {
                "."
            } else {
                "backend"
            };
            (cwd.to_owned(), "cargo", arguments)
        }
    })
}

fn select(ctx: &Context, file: &str) -> Result<(Runner, Selection)> {
    let path = ctx.root.join(file);
    ensure!(path.exists(), "there is no {file}");
    if let Some((package, inner)) = unit_tests::package_of(file) {
        ensure!(
            !inner.starts_with("integration_test"),
            "{file} drives a stack; run `cargo xtask e2e panel-web --only <id>`"
        );
        ensure!(
            path.is_dir() || inner.ends_with("_test.dart"),
            "{file} holds no Flutter tests; their files end in `_test.dart`"
        );
        return Ok((Runner::Flutter(package), Selection::Path(inner.to_owned())));
    }
    if file.starts_with("services/") && file.ends_with(".kt") {
        let (project, suites) = gradle::suites(ctx, file)?;
        return Ok((Runner::Gradle, Selection::Suites { project, suites }));
    }
    if file.ends_with(".rs") {
        return crate_of(ctx, file);
    }
    bail!(
        "{file} is no Dart, Kotlin or Rust test file; `cargo xtask ready` runs what a change needs"
    )
}

/// The crate a Rust file belongs to and the module path of its tests.
fn crate_of(ctx: &Context, file: &str) -> Result<(Runner, Selection)> {
    ensure!(
        !file.starts_with("backend/tests/"),
        "{file} needs the component suite; run `cargo xtask components`"
    );
    let folder = Path::new(file)
        .ancestors()
        .skip(1)
        .find(|folder| ctx.root.join(folder).join("Cargo.toml").is_file())
        .with_context(|| format!("no crate holds {file}"))?;
    let inner = Path::new(file).strip_prefix(folder)?;
    let mut arguments = if folder == Path::new("xtask") {
        vec!["--manifest-path".to_owned(), XTASK.to_owned()]
    } else {
        ensure!(
            folder.starts_with("backend"),
            "{file} is in no crate a check tests"
        );
        let manifest: toml::Table =
            fs::read_to_string(ctx.root.join(folder).join("Cargo.toml"))?.parse()?;
        let name = manifest
            .get("package")
            .and_then(|package| package.get("name")?.as_str())
            .with_context(|| format!("{} names no package", folder.display()))?;
        vec!["--package".to_owned(), name.to_owned()]
    };
    if let Ok(target) = inner.strip_prefix("tests") {
        let target = target
            .components()
            .next()
            .map(|first| PathBuf::from(first.as_os_str()).with_extension(""))
            .with_context(|| format!("{file} is no test file"))?;
        arguments.extend(["--test".to_owned(), target.display().to_string()]);
        return Ok((Runner::Cargo(arguments), Selection::Module(String::new())));
    }
    let mut module: Vec<String> = inner
        .strip_prefix("src")
        .with_context(|| format!("{file} is in neither `src` nor `tests`"))?
        .with_extension("")
        .iter()
        .map(|part| part.to_string_lossy().into_owned())
        .collect();
    if matches!(
        module.last().map(String::as_str),
        Some("mod" | "lib" | "main")
    ) {
        module.pop();
    }
    let module = if module.is_empty() {
        String::new()
    } else {
        format!("{}::", module.join("::"))
    };
    Ok((Runner::Cargo(arguments), Selection::Module(module)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::TempRoot;

    /// The command line for `files`, which must share a runner.
    fn command(root: &TempRoot, files: &[&str], name: Option<&str>) -> String {
        let mut selections = Vec::new();
        let mut runners = Vec::new();
        for file in files {
            let (runner, selection) = select(&root.ctx, file).unwrap();
            selections.push(selection);
            runners.push(runner);
        }
        runners.dedup();
        let [runner] = &runners[..] else {
            panic!("{runners:?}")
        };
        let (cwd, program, arguments) = invocation(&root.ctx, runner, &selections, name).unwrap();
        format!("{cwd}$ {program} {}", arguments.join(" "))
    }

    #[test]
    fn panel_tests_run_in_the_package_that_holds_them() {
        let root = TempRoot::new();
        root.write("panel/test/a_test.dart", "");
        root.write("panel/test/b/c_test.dart", "");
        root.write("panel/widgetbook/test/w_test.dart", "");
        let mixed = command(
            &root,
            &["panel/test/a_test.dart", "panel/test/b"],
            Some("opens it"),
        );
        let workers = mixed
            .strip_prefix("panel$ flutter test --concurrency=")
            .unwrap()
            .strip_suffix(" --plain-name opens it test/a_test.dart test/b")
            .unwrap();
        assert!(workers.parse::<u64>().unwrap() > 0);
        assert_eq!(
            command(&root, &["panel/widgetbook/test/w_test.dart"], None),
            "panel/widgetbook$ flutter test --concurrency=4 test/w_test.dart"
        );
    }

    #[test]
    fn kotlin_tests_run_as_the_suites_their_file_declares() {
        let root = TempRoot::new();
        root.write(
            "services/settings.gradle.kts",
            "includeProject(\"realm\", \"runtime/realm\")\n",
        );
        root.write(
            "services/runtime/realm/src/test/kotlin/OwnersTest.kt",
            "package com.example.realm\n\nval OwnersTest by testSuite {\n    val inner by lazy { 1 }\n}\nval More by testSuite(\"m\") {}\n",
        );
        root.write(
            "services/imprint/model/src/test/kotlin/ModelTest.kt",
            "package com.example\nval ModelTest by testSuite {}\n",
        );
        let files = [
            "services/runtime/realm/src/test/kotlin/OwnersTest.kt",
            "services/imprint/model/src/test/kotlin/ModelTest.kt",
        ];
        let list = root.path(".xtask/tests/kotlin.tsv");
        assert_eq!(
            command(&root, &files, None),
            format!(
                "services$ ./gradlew --continue -Ptypewriter.tests={} :imprint:imprint-model:test \
                 :realm:test",
                list.display()
            )
        );
        assert_eq!(
            fs::read_to_string(list).unwrap(),
            ":imprint:imprint-model\tcom.example.ModelTest\n\
             :realm\tcom.example.realm.More\n\
             :realm\tcom.example.realm.OwnersTest\n"
        );
        assert_eq!(
            command(&root, &files[..1], Some("owns")),
            "services$ ./gradlew --continue :realm:test --tests \
             /com.example.realm.OwnersTest/*owns* --tests /com.example.realm.More/*owns*"
        );
    }

    #[test]
    fn a_kotlin_test_brings_the_panels_fixtures_up_to_date_only_when_it_reads_them() {
        let sources = |suite: &str| {
            sources(&BTreeMap::from([(
                Runner::Gradle,
                vec![Selection::Suites {
                    project: ":realm".to_owned(),
                    suites: vec![format!("com.typewritermc.realm.edit.{suite}")],
                }],
            )]))
        };
        assert!(!sources("FieldEditTest").contains(&"creation-fixtures"));
        assert!(sources("PanelCreationCommitTest").contains(&"creation-fixtures"));
    }

    #[test]
    fn rust_tests_run_by_the_module_their_file_is() {
        let root = TempRoot::new();
        root.write("xtask/Cargo.toml", "[package]\nname = \"xtask\"\n");
        root.write("xtask/src/review/mod.rs", "");
        root.write("xtask/src/graph.rs", "");
        root.write(
            "backend/access/auth/Cargo.toml",
            "[package]\nname = \"auth\"\n",
        );
        root.write("backend/access/auth/tests/sign_in.rs", "");
        assert_eq!(
            command(
                &root,
                &["xtask/src/review/mod.rs", "xtask/src/graph.rs"],
                None
            ),
            ".$ cargo test --locked --manifest-path xtask/Cargo.toml -- review:: graph::"
        );
        assert_eq!(
            command(&root, &["backend/access/auth/tests/sign_in.rs"], None),
            "backend$ cargo test --locked --package auth --test sign_in --"
        );
        root.write("xtask/src/main.rs", "");
        assert_eq!(
            command(&root, &["xtask/src/graph.rs", "xtask/src/main.rs"], None),
            ".$ cargo test --locked --manifest-path xtask/Cargo.toml --",
            "the crate's root file selects every test"
        );
    }

    #[test]
    fn a_cargo_run_that_ran_none_of_the_asked_tests_is_named() {
        let module = |name: &str| Selection::Module(name.to_owned());
        let log = "running 1 test\ntest graph::tests::selects ... ok\n";
        assert_eq!(unmatched(&[module("graph::")], None, log), None);
        assert_eq!(unmatched(&[module("")], None, log), None);
        assert_eq!(unmatched(&[module("graph::")], Some("selects"), log), None);
        assert_eq!(
            unmatched(&[module("graph::"), module("gitops::")], None, log).unwrap(),
            "in gitops"
        );
        assert_eq!(
            unmatched(&[module("gitops::")], Some("selects"), log).unwrap(),
            "with \"selects\" in its name"
        );
        assert!(unmatched(&[module("")], None, "running 0 tests\n").is_some());
    }

    #[test]
    fn a_file_another_command_runs_names_that_command() {
        let root = TempRoot::new();
        for (file, reason) in [
            (
                "panel/integration_test/a_test.dart",
                "cargo xtask e2e panel-web",
            ),
            ("panel/lib/a.dart", "_test.dart"),
            (
                "services/a/src/gameTest/kotlin/A.kt",
                "cargo xtask e2e game",
            ),
            ("backend/tests/component/a.rs", "cargo xtask components"),
        ] {
            root.write(file, "");
            let refused = select(&root.ctx, file).unwrap_err().to_string();
            assert!(refused.contains(reason), "{file}: {refused}");
        }
        assert!(select(&root.ctx, "panel/test/missing_test.dart").is_err());
    }
}
