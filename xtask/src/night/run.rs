//! Runs one section of the night in full and writes what it found: `facts.json` and, for the parts with a
//! short list, `lines.tsv`.

use std::collections::BTreeSet;
use std::fs::{self, File};
use std::path::Path;
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

use anyhow::{Context as _, Result, anyhow, bail};

use super::history::{self, FACTS, Facts, LINES, Lines, Sections};
use super::incident::{KEPT_SOURCES, Section, step_test};
use crate::cluster::report::{self, Report};
use crate::e2e::{self, E2eArgs, Stage, Suite};
use crate::graph::{self, Area, Reuse};
use crate::lock::HeavyTurn;
use crate::measured::{self, Broken, Ran};
use crate::process::Group;
use crate::results;
use crate::short_list::Part;
use crate::short_list::rules::TestRules;
use crate::unit_tests::{self, Cases, Request};
use crate::{CommandExt as _, Context, evidence, generate, panel, process};

/// Fails when a test failed or the section did not finish, after writing what it found.
pub fn run(ctx: &Context, section: Section, out: &Path) -> Result<()> {
    process::install_interrupt_handler();
    fs::create_dir_all(out).with_context(|| format!("cannot create {}", out.display()))?;
    let out = &out.canonicalize()?;
    let mut found = Found::default();
    let ended = match section {
        Section::Kotlin | Section::Panel => with_a_short_list(ctx, section, &mut found),
        _ => whole(ctx, section, out, &mut found),
    };
    if let Err(error) = &ended {
        found.trouble.get_or_insert_with(|| format!("{error:#}"));
    }
    let commit = ctx
        .tool(".", "git", &["rev-parse", "HEAD"])
        .output_text()?
        .trim()
        .to_owned();
    fs::write(out.join(LINES), history::render_lines(&found.lines))?;
    let facts = facts(section, commit, found);
    history::write_json(
        &out.join(FACTS),
        &Sections::from([(section, facts.clone())]),
    )?;
    let tests: usize = facts.units.values().map(|unit| unit.tests.len()).sum();
    let failed: Vec<String> = facts
        .failures()
        .map(|(test, ..)| test.to_string())
        .collect();
    println!(
        "{}: {tests} tests, {} failed, in {}",
        section.name(),
        failed.len(),
        out.join(FACTS).display()
    );
    if let Some(cluster) = &facts.cluster {
        print!("{cluster}");
    }
    if let Some(trouble) = facts.trouble {
        bail!("{} did not finish: {trouble}", section.name());
    }
    if let Some(first) = failed.first() {
        bail!("{} of {tests} tests failed, first {first}", failed.len());
    }
    Ok(())
}

/// What a section found, as everybody can read it: the facts go to a public branch and into the night's
/// message.
fn facts(section: Section, commit: String, found: Found) -> Facts {
    let private = section.holds_secrets();
    let kept = if found.sealed { SEALED } else { PRIVATE };
    let mut facts = Facts {
        commit,
        seed: found.seed,
        trouble: found.trouble.map(|trouble| match (private, found.stage) {
            (true, Some(stage)) => format!("it stopped while {}, and {kept}", stage.says()),
            (true, None) => format!("it stopped early, and {kept}"),
            (false, _) => trouble,
        }),
        cluster: found.cluster,
        ..Facts::default()
    };
    for mut ran in found.ran {
        if private && let Some(broken) = &mut ran.failure {
            broken.message.clear();
        }
        facts.add(ran);
    }
    facts
}

/// Why nothing more is said about a section that holds secrets. Looking for the secrets in its text would
/// miss the ones nobody thought of.
const PRIVATE: &str = "its text stays on the machine it ran on, because it can hold secrets";
const SEALED: &str =
    "its text is encrypted beside the facts, because it can hold secrets (harness/night-key.txt)";

/// Who can read the encrypted text of a night, as `age` takes it.
const READERS: &str = "harness/night-key.txt";

/// Runs the suite of a section that holds secrets with all it prints in a file, since the log of a job is
/// public too. Notes in `found` what everybody may know of a failure, leaves the file encrypted in `out`
/// and says how it ended.
fn run_in_private(
    ctx: &Context,
    suite: Suite,
    out: &Path,
    found: &mut Found,
) -> Result<Result<()>> {
    let logs = ctx.root.join(".xtask/logs");
    fs::create_dir_all(&logs)?;
    let path = logs.join(format!("night-{}.log", suite.name()));
    let log = File::create(&path)?;
    let report = ctx.root.join(report::FILE);
    // One of an earlier run says nothing about this one.
    let _ = fs::remove_file(&report);
    let mut command = Command::new(process::this_program()?);
    command
        .args(["e2e", suite.name()])
        .current_dir(&ctx.root)
        .log_output(Some(&log))?;
    let status = Group::spawn(&mut command)?.wait(None)?;
    let printed = fs::read(&path).with_context(|| format!("cannot read {}", path.display()))?;
    let printed = String::from_utf8_lossy(&printed);
    found.stage = Stage::last_in(&printed);
    if status.success() {
        return Ok(Ok(()));
    }
    let mut cluster = match fs::read(&report).map(|kept| serde_json::from_slice::<Report>(&kept)) {
        Ok(Ok(cluster)) => cluster,
        // It failed before there was a cluster to ask.
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Report::default(),
        // The error can quote the report, which is then not what this may print.
        Ok(Err(_)) | Err(_) => {
            println!("what the cluster said in public cannot be read");
            Report::default()
        }
    };
    cluster.steps = report::steps_in(&printed);
    found.cluster = Some(cluster).filter(|it| *it != Report::default());
    found.sealed = match seal(ctx, &path, out) {
        Ok(()) => true,
        // The failure it is about matters more.
        Err(error) => {
            println!(
                "the private text of {} is not kept: {error:#}",
                suite.name()
            );
            false
        }
    };
    Ok(Err(anyhow!("{status}")))
}

/// Leaves `text` in `out` for [`READERS`] only, since everybody can download what is there.
fn seal(ctx: &Context, text: &Path, out: &Path) -> Result<()> {
    let name = text.file_name().context("the text has no name")?;
    let sealed = out.join(name).with_extension("log.age");
    let mut age = ctx.tool(".", "age", &["--encrypt", "--recipients-file", READERS]);
    age.arg("--output").arg(&sealed).arg(text);
    age.run().inspect_err(|_| {
        // Half of it cannot be read.
        let _ = fs::remove_file(&sealed);
    })
}

#[derive(Default)]
struct Found {
    ran: Vec<Ran>,
    lines: Lines,
    seed: Option<String>,
    trouble: Option<String>,
    /// How far a section that holds secrets came, which can be told when its trouble cannot.
    stage: Option<Stage>,
    cluster: Option<Report>,
    /// Whether all it printed is beside the facts, encrypted.
    sealed: bool,
}

/// Every test in its full form. What is too slow for the short list that way runs again in its short
/// form, because that is the form a place on the list costs and proves.
fn with_a_short_list(ctx: &Context, section: Section, found: &mut Found) -> Result<()> {
    let part = section
        .short_list()
        .context("the section has no short list")?;
    generate::generate(ctx, &graph::sources_of(part))?;
    let mut turn = HeavyTurn::acquire(&format!("night {}", part.name()))?;
    let logs = ctx.root.join(".xtask/logs");
    fs::create_dir_all(&logs)?;
    let log_file = logs.join(format!("night-{}.log", part.name()));
    let log = unit_tests::log(&log_file)?;
    let seed = new_seed()?;
    found.seed = Some(seed.clone());
    if part == Part::Panel {
        for (step, ended) in [
            (KEPT_SOURCES, generate::compare_with_nothing_kept(ctx, &log)),
            ("panel:analyze", panel::analyze(ctx, &log)),
        ] {
            if let Err(error) = ended {
                found.ran.push(failed_step(step, format!("{error:#}")));
            }
        }
    }

    // Beside the facts and not among them, which are kept and handed on.
    let folder = ctx.root.join(".xtask/recorded").join(part.name());
    if folder.exists() {
        fs::remove_dir_all(&folder)?;
    }
    let recorded = folder.join("full");
    let all = BTreeSet::new();
    let mut request = Request {
        part,
        units: &all,
        cases: Cases::Full,
        record: Some(&recorded),
        seed: Some(&seed),
    };
    let launch = &|command: &mut _| Group::spawn(command)?.wait(None);
    let full = unit_tests::run(ctx, &request, &log, launch)?;
    found.trouble = full.trouble;
    found.ran.extend(full.ran);
    if part == Part::Kotlin {
        let tasks = measured::failed_gradle_tasks(&fs::read_to_string(&log_file)?);
        if let Some(task) = tasks.iter().find(|task| task.contains(":compile")) {
            // Its tests are missing, whatever the others did.
            found.trouble = Some(format!("{task} failed"));
        } else if let Some(missing) = &full.missing {
            found.trouble = Some(missing.clone());
        } else if !tasks.is_empty() {
            found.trouble = None;
        }
        found.ran.extend(
            tasks
                .iter()
                .map(|task| failed_step(task, format!("see {}", log_file.display()))),
        );
    }
    found.lines = history::recorded(&recorded, part)?;

    let limit = u64::from(TestRules::load(ctx)?.limits.automatic_test_seconds) * 1000;
    let slow: BTreeSet<String> = found
        .ran
        .iter()
        .filter(|it| it.millis > limit)
        .map(|it| it.test.unit.clone())
        .collect();
    if !slow.is_empty() && found.trouble.is_none() {
        let recorded = folder.join("short");
        request.units = &slow;
        request.cases = Cases::Short;
        request.record = Some(&recorded);
        request.seed = None;
        let short = unit_tests::run(ctx, &request, &log, launch)?;
        found.trouble = short.trouble;
        found.ran = short_prices(std::mem::take(&mut found.ran), short.ran);
        found.lines.extend(history::recorded(&recorded, part)?);
    }
    turn.record_outcome(found.trouble.is_none() && found.ran.iter().all(|it| it.failure.is_none()));
    Ok(())
}

/// `full` with the time each test of `short` takes there. A failure in either form counts.
fn short_prices(full: Vec<Ran>, short: Vec<Ran>) -> Vec<Ran> {
    let mut all = full;
    for ran in short {
        match all.iter_mut().find(|it| it.test == ran.test) {
            Some(known) => {
                known.millis = ran.millis;
                known.failure = known.failure.take().or(ran.failure);
            }
            None => all.push(ran),
        }
    }
    all
}

fn failed_step(step: &str, message: String) -> Ran {
    Ran {
        test: step_test(step),
        millis: 0,
        failure: Some(Broken {
            message,
            own_check: false,
        }),
    }
}

/// A new start for tonight's random searches, which `cargo xtask test --night` repeats.
fn new_seed() -> Result<String> {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .context("the clock is before 1970")?;
    Ok((now.as_nanos() % 1_000_000_000).to_string())
}

/// A section that has no short list, which runs before a merge as it does here or not at all.
fn whole(ctx: &Context, section: Section, out: &Path, found: &mut Found) -> Result<()> {
    let suites: &[Suite] = match section {
        Section::JourneysBrowser => &[Suite::PanelWeb],
        Section::JourneysGame => &[Suite::Game, Suite::Playtest, Suite::OldestPaper],
        Section::Desktop => &[Suite::Panel],
        Section::Full => &[Suite::Full],
        Section::Rust => {
            return steps(
                ctx,
                &[
                    Area::Backend,
                    Area::Components,
                    Area::Protocol,
                    Area::Gitops,
                    Area::Docs,
                    Area::Xtask,
                ],
                found,
            );
        }
        Section::Scale => return steps(ctx, &[Area::RealmScale], found),
        Section::Kotlin | Section::Panel => unreachable!("they have a short list"),
    };
    for suite in suites {
        let ended = if section.holds_secrets() {
            run_in_private(ctx, *suite, out, found)?
        } else {
            e2e::run(ctx, &E2eArgs::only(*suite, Vec::new()))
        };
        let file = ctx
            .root
            .join(evidence::RESULTS)
            .join(suite.results())
            .join("test_run.json");
        let ran = match results::read(&file) {
            Ok(run) => Some(measured::suite(suite.name(), &run)?),
            Err(_) => None,
        };
        add_suite(found, *suite, ran, ended);
    }
    Ok(())
}

/// Adds what `suite` ran, none when it left no results, and how it ended.
fn add_suite(found: &mut Found, suite: Suite, ran: Option<Vec<Ran>>, ended: Result<()>) {
    let said = ran
        .iter()
        .flatten()
        .any(|scenario| scenario.failure.is_some());
    let trouble = match (ended, &ran) {
        // The suite says it failed when a scenario did, which the scenario says better.
        (Err(_), _) if said => None,
        (Err(error), _) => Some(format!("{}: {error:#}", suite.name())),
        (Ok(()), None) => Some(format!("{} left no results", suite.name())),
        (Ok(()), Some(_)) => None,
    };
    found.ran.extend(ran.into_iter().flatten());
    found.trouble = found.trouble.take().or(trouble);
}

fn steps(ctx: &Context, areas: &[Area], found: &mut Found) -> Result<()> {
    let steps = graph::select(areas);
    let failed = graph::run(ctx, &steps, Reuse { rerun: true })?;
    for step in steps {
        let Some(failed) = failed.iter().find(|it| it.step == step.name) else {
            found.ran.push(Ran {
                failure: None,
                ..failed_step(step.name, String::new())
            });
            continue;
        };
        let tests = match &failed.log {
            Some(log) => {
                let text = fs::read_to_string(log)
                    .with_context(|| format!("cannot read {}", log.display()))?;
                measured::cargo_failures(step.name, &text)
            }
            None => Vec::new(),
        };
        if tests.is_empty() {
            found.ran.push(failed_step(step.name, failed.why.clone()));
        }
        found.ran.extend(tests);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::short_list::TestId;
    use crate::test_support::TempRoot;

    fn ran(name: &str, millis: u64, fails: bool) -> Ran {
        Ran {
            test: TestId {
                unit: ":a A".to_owned(),
                name: name.to_owned(),
            },
            millis,
            failure: fails.then(|| Broken {
                message: "no".to_owned(),
                own_check: true,
            }),
        }
    }

    #[test]
    fn what_a_section_with_secrets_says_never_reaches_the_facts() {
        let found = |section| {
            let facts = facts(
                section,
                "c".to_owned(),
                Found {
                    trouble: Some("kubectl said: token abc".to_owned()),
                    ran: vec![ran("signs in", 12, true), ran("opens", 5, false)],
                    stage: Some(Stage::Release),
                    ..Found::default()
                },
            );
            serde_json::to_string(&facts).unwrap()
        };
        let full = found(Section::Full);
        assert!(!full.contains("token abc"), "{full}");
        assert!(!full.contains("\"no\""), "{full}");
        // Where it stopped, which test failed and how long it took still count.
        assert!(full.contains(Stage::Release.says()), "{full}");
        assert!(full.contains("signs in") && full.contains("12"), "{full}");
        assert!(full.contains("own_check"), "{full}");
        let game = found(Section::JourneysGame);
        assert!(
            game.contains("token abc") && game.contains("\"no\""),
            "{game}"
        );
    }

    #[test]
    fn what_cannot_be_encrypted_leaves_nothing_behind() {
        let root = TempRoot::new();
        root.write(READERS, "nobody\n");
        root.write("night-full.log", "token abc");
        let out = root.dir("out");
        root.write("out/night-full.log.age", "half of it");
        assert!(seal(&root.ctx, &root.path("night-full.log"), &out).is_err());
        assert_eq!(fs::read_dir(out).unwrap().count(), 0);
    }

    #[test]
    fn a_suite_that_breaks_is_told_beside_a_failure_of_another_one() {
        let mut found = Found::default();
        add_suite(
            &mut found,
            Suite::Game,
            Some(vec![ran("opens", 5, true)]),
            Err(anyhow::anyhow!("1 failed")),
        );
        assert_eq!(found.trouble, None);
        add_suite(
            &mut found,
            Suite::OldestPaper,
            None,
            Err(anyhow::anyhow!("no build")),
        );
        assert!(found.trouble.unwrap().contains("no build"));
    }

    #[test]
    fn a_slow_test_costs_its_short_form_and_keeps_what_its_full_form_found() {
        let full = vec![ran("search", 60_000, true), ran("quick", 10, false)];
        let short = vec![ran("search", 900, false), ran("quick", 12, false)];
        assert_eq!(
            short_prices(full, short),
            [ran("search", 900, true), ran("quick", 12, false)]
        );
    }
}
