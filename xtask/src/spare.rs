//! Runs in spare time. `ready` answers quickly because it runs the short list; the other tests that touch
//! the change run afterwards, while nobody else needs the machine. Nobody waits for them, and they only say
//! something when a test fails with the change and passes without it.
//!
//! `ready` leaves a wish: a commit with the files as they are. One runner per machine serves the wishes, in a
//! checkout of its own, so nobody has to stop editing for it. It gives the machine back as soon as another
//! run wants it, and drops a wish once the worktree left a newer one.

use std::cell::Cell;
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File, OpenOptions};
use std::io::Write as _;
use std::os::unix::process::CommandExt as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

use anyhow::{Context as _, Result, bail};
use serde::{Deserialize, Serialize};

use crate::lock::{self, HELD_BY_PARENT, HeavyTurn};
use crate::measured::Ran;
use crate::night::history::{History, Lines};
use crate::process::{self, Group};
use crate::results::Quarantine;
use crate::review::change::{Change, copy_index, git};
use crate::short_list::{Part, TestId};
use crate::unit_tests::{self, Cases, Request};
use crate::{CommandExt as _, Context, generate, graph, open_failures, ready};

/// How long the tests of one turn take together, by the last night. A turn that is taken back starts over.
const TURN_MILLIS: u64 = 30_000;
/// How often a turn starts over before the machine is too busy for it.
const ATTEMPTS: u32 = 20;
/// How long to wait before asking for the machine again.
const PATIENCE: Duration = Duration::from_secs(5);
const NEWS: &str = ".xtask/spare-news.txt";

/// The files of a worktree as they were when `ready` passed.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct Wish {
    worktree: PathBuf,
    /// The same files on the same commit give the same hash, so asking `ready` twice wishes once.
    commit: String,
    /// The commit the change is compared with.
    base: String,
    served: bool,
}

/// Wishes for the tests `ready` left out, and starts the runner.
pub fn leave(ctx: &Context) -> Result<()> {
    let Some(shared) = &ctx.shared else {
        return Ok(());
    };
    let wish = Wish {
        worktree: ctx.root.clone(),
        commit: snapshot(ctx)?,
        base: Change::load(ctx, None)?.base,
        served: false,
    };
    let folder = shared.join("spare");
    if keep(&folder, &wish)? {
        start_runner(ctx, &folder)?;
    }
    Ok(())
}

/// A commit of every file as it is now, untracked ones included, that no branch names. The index stays as
/// it is.
fn snapshot(ctx: &Context) -> Result<String> {
    let folder = ctx.root.join(".xtask");
    fs::create_dir_all(&folder)?;
    let index = folder.join(format!("spare-index-{}", std::process::id()));
    // Starting from the real one, Git only reads the files that changed.
    copy_index(ctx, &index)?;
    let made = (|| {
        git(ctx, &["add", "--all"])
            .env("GIT_INDEX_FILE", &index)
            .run()?;
        let tree = git(ctx, &["write-tree"])
            .env("GIT_INDEX_FILE", &index)
            .output_text()?;
        let mut commit = git(
            ctx,
            &["commit-tree", tree.trim(), "-p", "HEAD", "-m", "ready"],
        );
        for role in ["AUTHOR", "COMMITTER"] {
            commit
                .env(format!("GIT_{role}_NAME"), "xtask")
                .env(format!("GIT_{role}_EMAIL"), "xtask@localhost")
                .env(format!("GIT_{role}_DATE"), "2000-01-01T00:00:00Z");
        }
        Ok(commit.output_text()?.trim().to_owned())
    })();
    let _ = fs::remove_file(&index);
    made
}

/// Writes `wish` over an older one of its worktree, and says whether it is new.
fn keep(folder: &Path, wish: &Wish) -> Result<bool> {
    let wishes = folder.join("wishes");
    fs::create_dir_all(&wishes).with_context(|| format!("cannot create {}", wishes.display()))?;
    if known(folder, wish)?.is_some_and(|known| known.commit == wish.commit) {
        return Ok(false);
    }
    write(folder, wish)?;
    Ok(true)
}

fn file_of(folder: &Path, wish: &Wish) -> PathBuf {
    // Two checkouts can have the same folder name.
    let name = wish.worktree.to_string_lossy().replace('/', "+");
    folder.join("wishes").join(format!("{name}.json"))
}

fn known(folder: &Path, wish: &Wish) -> Result<Option<Wish>> {
    match fs::read(file_of(folder, wish)) {
        Ok(text) => Ok(serde_json::from_slice(&text).ok()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(error).context("cannot read a wish"),
    }
}

fn write(folder: &Path, wish: &Wish) -> Result<()> {
    let path = file_of(folder, wish);
    let partial = path.with_extension(format!("{}.partial", std::process::id()));
    fs::write(&partial, serde_json::to_vec_pretty(wish)?)?;
    fs::rename(&partial, &path).with_context(|| format!("cannot write {}", path.display()))
}

/// The wish that waits longest. Forgets those of worktrees that are gone.
fn next(folder: &Path) -> Result<Option<Wish>> {
    let mut waiting = Vec::new();
    for entry in fs::read_dir(folder.join("wishes"))? {
        let path = entry?.path();
        if path.extension().is_none_or(|it| it != "json") {
            continue;
        }
        let Some(wish) = fs::read(&path)
            .ok()
            .and_then(|text| serde_json::from_slice::<Wish>(&text).ok())
        else {
            continue;
        };
        if !wish.worktree.join(".git").exists() {
            let _ = fs::remove_file(&path);
        } else if !wish.served {
            waiting.push((fs::metadata(&path)?.modified()?, wish));
        }
    }
    waiting.sort_by_key(|(since, _)| *since);
    Ok(waiting.into_iter().next().map(|(_, wish)| wish))
}

/// Whether the worktree of `wish` has not asked for something newer.
fn is_newest(folder: &Path, wish: &Wish) -> bool {
    wish.worktree.join(".git").exists()
        && known(folder, wish).is_ok_and(|known| known.is_some_and(|it| it.commit == wish.commit))
}

/// Starts `cargo xtask spare` apart from this process and its session. One that finds another runner ends.
fn start_runner(ctx: &Context, folder: &Path) -> Result<()> {
    let log = File::create(folder.join("start.log"))?;
    let mut line: Vec<&str> = ctx.launcher.to_vec();
    line.extend(["nice", "-n", "19"]);
    let mut command = Command::new(line[0]);
    command
        .args(&line[1..])
        .arg(std::env::current_exe()?)
        .arg("spare")
        .env_remove(HELD_BY_PARENT)
        .current_dir(&ctx.root)
        .process_group(0)
        .stdin(Stdio::null())
        .stdout(log.try_clone()?)
        .stderr(log)
        .spawn()
        .context("cannot start the runner")?;
    Ok(())
}

/// Serves every wish of this machine, unless another runner does.
pub fn run(ctx: &Context) -> Result<()> {
    process::install_interrupt_handler();
    let shared = ctx
        .shared
        .as_ref()
        .context("only a developer's machine has spare time")?;
    let folder = shared.join("spare");
    fs::create_dir_all(folder.join("wishes"))?;
    let path = folder.join("runner.lock");
    let one = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(&path)?;
    // Asked again after letting go, for a wish whose runner found this one still there.
    while next(&folder)?.is_some() && lock::try_lock(&one, &path)? {
        while let Some(wish) = next(&folder)? {
            let log = unit_tests::log(&folder.join("spare.log"))?;
            if let Err(error) = checkout(ctx, &folder)
                .and_then(|at| serve(&at, &wish, &mut OnMachine::new(&at, &folder, &wish, &log)))
            {
                writeln!(&log, "gave up: {error:#}")?;
            }
            if process::interrupted() {
                bail!("interrupted");
            }
            if is_newest(&folder, &wish) {
                write(
                    &folder,
                    &Wish {
                        served: true,
                        ..wish
                    },
                )?;
            }
        }
        one.unlock()?;
    }
    Ok(())
}

/// The runner's own checkout, which stays for its compiled output.
fn checkout(ctx: &Context, folder: &Path) -> Result<Context> {
    let at = ctx.at(folder.join("checkout"));
    if !at.root.join(".git").exists() {
        let path = at.root.display().to_string();
        // Forced, since Git still knows one whose folder was removed with the rest of the cache.
        git(
            ctx,
            &[
                "worktree", "add", "--quiet", "--force", "--detach", &path, "HEAD",
            ],
        )
        .run()?;
    }
    Ok(at)
}

/// Runs units of a part on a commit. None once nobody needs the answer any more.
trait Runs {
    fn units(
        &mut self,
        commit: &str,
        part: Part,
        units: &BTreeSet<String>,
    ) -> Result<Option<Vec<Ran>>>;
}

fn visit(at: &Context, commit: &str) -> Result<()> {
    git(at, &["checkout", "--quiet", "--force", "--detach", commit]).run()
}

/// Runs what touches the change of `wish` and tells its worktree which tests fail because of it.
fn serve(at: &Context, wish: &Wish, runs: &mut dyn Runs) -> Result<()> {
    visit(at, &wish.commit)?;
    let quarantine = Quarantine::load(at)?;
    for Batch { part, units } in work(at, &wish.base)? {
        let Some(ran) = runs.units(&wish.commit, part, &units)? else {
            return Ok(());
        };
        let mut guilty = failures(&ran, &quarantine);
        if guilty.is_empty() {
            continue;
        }
        // A test that fails now and then is for the night, and so is one the change did not break.
        for (commit, guilty_fails) in [(&wish.commit, true), (&wish.base, false)] {
            let units = guilty.iter().map(|test| test.unit.clone()).collect();
            let Some(ran) = runs.units(commit, part, &units)? else {
                return Ok(());
            };
            let failed = failures(&ran, &quarantine);
            guilty.retain(|test| failed.contains(test) == guilty_fails);
            if guilty.is_empty() {
                break;
            }
        }
        if !guilty.is_empty() {
            tell(&at.at(wish.worktree.clone()), part, &guilty)?;
        }
    }
    Ok(())
}

fn failures(ran: &[Ran], quarantine: &Quarantine) -> BTreeSet<TestId> {
    ran.iter()
        .filter(|it| it.failure.is_some() && !quarantine.holds(&it.test))
        .map(|it| it.test.clone())
        .collect()
}

/// What one turn of the machine runs.
#[derive(Debug, PartialEq, Eq)]
struct Batch {
    part: Part,
    units: BTreeSet<String>,
}

/// The tests that touch the change checked out in `at` and that `ready` did not run.
fn work(at: &Context, base: &str) -> Result<Vec<Batch>> {
    // Nothing else on this machine has to ask for it, so without this an old night would choose, or none.
    let history = History::fetched(at);
    // The last night can have ended before it recorded anything.
    let mut recorded = None;
    for night in history.nights()?.into_iter().rev().take(7) {
        let lines = history.lines(night)?;
        if !lines.is_empty() {
            recorded = Some((lines, history.facts(night)?));
            break;
        }
    }
    let Some((lines, facts)) = recorded else {
        return Ok(Vec::new());
    };
    let mut millis: BTreeMap<&str, u64> = BTreeMap::new();
    for (unit, facts) in facts.values().flat_map(|section| &section.units) {
        *millis.entry(unit).or_default() += facts.tests.values().map(|it| it.millis).sum::<u64>();
    }
    let changed: BTreeSet<String> = Change::load(at, Some(base))?
        .files
        .into_iter()
        .flat_map(|file| [Some(file.path), file.from])
        .flatten()
        .map(|path| path.to_string_lossy().into_owned())
        .collect();
    let mut batches = Vec::new();
    for part in Part::ALL {
        let ran = ready::selected(at, part, base)?;
        let mut left = ready::known_units(at, part)?;
        left.retain(|unit| !ran.contains(unit));
        batches.extend(batches_of(part, &left, &lines, &millis, &changed));
    }
    Ok(batches)
}

/// Those of `units` that ran a line of a `changed` file, the ones that ran most of them per second first,
/// in batches of [`TURN_MILLIS`].
fn batches_of(
    part: Part,
    units: &BTreeSet<String>,
    lines: &Lines,
    millis: &BTreeMap<&str, u64>,
    changed: &BTreeSet<String>,
) -> Vec<Batch> {
    let mut touching: Vec<(f64, u64, &String)> = units
        .iter()
        .filter_map(|unit| {
            let touched: usize = lines
                .get(unit)?
                .iter()
                .filter(|(source, _)| changed.contains(*source))
                .map(|(_, lines)| lines.len())
                .sum();
            let millis = millis.get(unit.as_str()).copied().unwrap_or(0).max(1);
            (touched > 0).then_some((touched as f64 / millis as f64, millis, unit))
        })
        .collect();
    touching.sort_by(|a, b| b.0.total_cmp(&a.0).then(a.2.cmp(b.2)));
    let mut batches: Vec<Batch> = Vec::new();
    let mut filled = 0;
    for (_, millis, unit) in touching {
        match batches.last_mut() {
            Some(batch) if filled + millis <= TURN_MILLIS => {
                batch.units.insert(unit.clone());
                filled += millis;
            }
            _ => {
                batches.push(Batch {
                    part,
                    units: BTreeSet::from([unit.clone()]),
                });
                filled = millis;
            }
        }
    }
    batches
}

/// Opens the failures in the worktree, so the next `ready` runs them, and leaves the news.
fn tell(worktree: &Context, part: Part, tests: &BTreeSet<TestId>) -> Result<()> {
    open_failures::open(worktree, part, tests)?;
    let mut news = OpenOptions::new()
        .create(true)
        .append(true)
        .open(worktree.root.join(NEWS))?;
    for test in tests {
        writeln!(news, "  {test}")?;
    }
    Ok(())
}

/// Prints what the runs in spare time found since the last time, once.
pub fn tell_news(ctx: &Context) -> Result<()> {
    let path = ctx.root.join(NEWS);
    match fs::read_to_string(&path) {
        Ok(news) => {
            eprint!(
                "In spare time these tests failed with your change and passed without it:\n{news}\
                 `cargo xtask ready` runs them again.\n"
            );
            fs::remove_file(&path).context("cannot remove the told news")
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(error).context("cannot read what ran in spare time"),
    }
}

struct OnMachine<'a> {
    at: &'a Context,
    folder: &'a Path,
    wish: &'a Wish,
    log: &'a File,
}

impl<'a> OnMachine<'a> {
    fn new(at: &'a Context, folder: &'a Path, wish: &'a Wish, log: &'a File) -> Self {
        Self {
            at,
            folder,
            wish,
            log,
        }
    }

    /// Waits until the machine has room to spare. None once the wish is old.
    fn turn(&self, part: Part) -> Result<Option<HeavyTurn>> {
        loop {
            if !is_newest(self.folder, self.wish) {
                return Ok(None);
            }
            if process::interrupted() {
                bail!("interrupted");
            }
            if !lock::is_wanted()?
                && let Some(turn) = HeavyTurn::in_spare_time(&format!("spare {}", part.name()))?
            {
                return Ok(Some(turn));
            }
            thread::sleep(PATIENCE);
        }
    }
}

impl Runs for OnMachine<'_> {
    fn units(
        &mut self,
        commit: &str,
        part: Part,
        units: &BTreeSet<String>,
    ) -> Result<Option<Vec<Ran>>> {
        for _ in 0..ATTEMPTS {
            let Some(mut turn) = self.turn(part)? else {
                return Ok(None);
            };
            visit(self.at, commit)?;
            generate::step(self.at, Some(self.log), &graph::sources_of(part))?;
            let known = ready::known_units(self.at, part)?;
            let units: BTreeSet<String> = units.intersection(&known).cloned().collect();
            if units.is_empty() {
                return Ok(Some(Vec::new()));
            }
            let request = Request {
                part,
                units: &units,
                cases: Cases::Short,
                record: None,
                seed: None,
            };
            let taken_back = Cell::new(false);
            let report = unit_tests::run(self.at, &request, self.log, &|command| {
                let mut group = Group::spawn(command)?;
                loop {
                    if let Some(status) = group.child().try_wait()? {
                        return Ok(status);
                    }
                    if process::interrupted() {
                        bail!("interrupted");
                    }
                    if lock::is_wanted()? || !is_newest(self.folder, self.wish) {
                        taken_back.set(true);
                        bail!("someone else needs the machine");
                    }
                    thread::sleep(process::POLL);
                }
            });
            turn.record_outcome(report.as_ref().is_ok_and(|it| it.trouble.is_none()));
            if taken_back.get() {
                continue;
            }
            let report = report?;
            if let Some(trouble) = report.trouble {
                bail!("{trouble}");
            }
            return Ok(Some(report.ran));
        }
        bail!("the machine was needed {ATTEMPTS} times")
    }
}

#[cfg(test)]
mod tests {
    use std::time::SystemTime;

    use super::*;
    use crate::measured::Broken;
    use crate::test_support::TempRoot;

    fn wish(root: &TempRoot, commit: &str) -> Wish {
        root.dir(".git");
        Wish {
            worktree: root.path(""),
            commit: commit.to_owned(),
            base: "base".to_owned(),
            served: false,
        }
    }

    #[test]
    fn a_snapshot_has_every_file_as_it_is_and_leaves_the_index_alone() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", ".xtask\n");
        root.write("kept.txt", "old");
        root.write("gone.txt", "");
        root.git(&["add", "."]);
        root.commit("start");
        root.write("kept.txt", "new");
        root.write("untracked.txt", "");
        fs::remove_file(root.path("gone.txt")).unwrap();
        let status = root.git(&["status", "--short"]);

        let commit = snapshot(&root.ctx).unwrap();

        assert_eq!(
            root.git(&["ls-tree", "--name-only", &commit]),
            ".gitignore\nkept.txt\nuntracked.txt\n"
        );
        assert_eq!(root.git(&["show", &format!("{commit}:kept.txt")]), "new");
        assert_eq!(root.git(&["status", "--short"]), status);
        assert_eq!(snapshot(&root.ctx).unwrap(), commit, "the same files");
    }

    #[test]
    fn a_snapshot_has_an_edit_of_the_same_size_made_right_after_git_wrote_the_index() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        // The time Git cannot be told would give the edit away here, and not when both share a tick.
        root.git(&["config", "core.trustctime", "false"]);
        let tick = SystemTime::UNIX_EPOCH + Duration::from_secs(1_700_000_000);
        let at_tick = |path: &str| {
            File::options()
                .write(true)
                .open(root.path(path))
                .unwrap()
                .set_modified(tick)
                .unwrap();
        };
        root.write(".gitignore", ".xtask\n");
        root.write("a.txt", "old\n");
        at_tick("a.txt");
        root.git(&["add", "."]);
        root.commit("start");
        at_tick(".git/index");
        root.write("a.txt", "new\n");
        at_tick("a.txt");

        let commit = snapshot(&root.ctx).unwrap();

        assert_eq!(root.git(&["show", &format!("{commit}:a.txt")]), "new\n");
    }

    #[test]
    fn only_the_newest_files_of_a_worktree_wait_and_only_until_they_are_served() {
        let (shared, one, two) = (TempRoot::new(), TempRoot::new(), TempRoot::new());
        let folder = shared.path("");
        let old = wish(&one, "old");
        assert!(keep(&folder, &old).unwrap());
        assert!(!keep(&folder, &old).unwrap());
        let new = wish(&one, "new");
        assert!(keep(&folder, &new).unwrap());
        assert!(!is_newest(&folder, &old));
        assert_eq!(next(&folder).unwrap(), Some(new.clone()));

        let served = Wish {
            served: true,
            ..new
        };
        write(&folder, &served).unwrap();
        assert_eq!(next(&folder).unwrap(), None);
        assert!(
            !keep(&folder, &wish(&one, "new")).unwrap(),
            "served already"
        );

        keep(&folder, &wish(&two, "other")).unwrap();
        assert!(next(&folder).unwrap().is_some());
        fs::remove_dir_all(two.path(".git")).unwrap();
        assert_eq!(next(&folder).unwrap(), None, "its worktree is gone");
    }

    #[test]
    fn what_touches_a_changed_file_most_per_second_runs_first_in_short_turns() {
        let names = |names: &[&str]| names.iter().map(|it| (*it).to_owned()).collect();
        let ran = |source: &str, count: u32| {
            BTreeMap::from([(source.to_owned(), (1..=count).collect::<Vec<u32>>())])
        };
        let lines = Lines::from([
            ("quick".to_owned(), ran("changed.kt", 10)),
            ("slow".to_owned(), ran("changed.kt", 10)),
            ("long".to_owned(), ran("changed.kt", 10)),
            ("elsewhere".to_owned(), ran("other.kt", 10)),
            ("ran already".to_owned(), ran("changed.kt", 10)),
        ]);
        let millis = BTreeMap::from([("quick", 10), ("slow", 20_000), ("long", 25_000)]);
        let batches = batches_of(
            Part::Kotlin,
            &names(&["quick", "slow", "long", "elsewhere", "never recorded"]),
            &lines,
            &millis,
            &names(&["changed.kt"]),
        );
        let units: Vec<BTreeSet<String>> = batches.into_iter().map(|it| it.units).collect();
        assert_eq!(units, [names(&["quick", "slow"]), names(&["long"])]);
    }

    /// Answers with the failures it was given per commit, and counts how often it ran.
    struct Fake {
        fails: Vec<(&'static str, &'static str)>,
        flaky: Option<&'static str>,
        ran: Vec<String>,
    }

    impl Runs for Fake {
        fn units(
            &mut self,
            commit: &str,
            _: Part,
            units: &BTreeSet<String>,
        ) -> Result<Option<Vec<Ran>>> {
            self.ran.push(commit.to_owned());
            let first = self.ran.len() == 1;
            Ok(Some(
                units
                    .iter()
                    .map(|unit| {
                        let fails = self.fails.contains(&(commit, unit.as_str()))
                            || (first && self.flaky == Some(unit.as_str()));
                        Ran {
                            test: TestId {
                                unit: unit.clone(),
                                name: "it".to_owned(),
                            },
                            millis: 1,
                            failure: fails.then(|| Broken {
                                message: "no".to_owned(),
                                own_check: true,
                            }),
                        }
                    })
                    .collect(),
            ))
        }
    }

    #[test]
    fn a_worktree_hears_only_of_what_its_change_broke() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", ".xtask\n");
        root.write("panel/lib/a.dart", "old\n");
        let files =
            ["broken", "broken_before", "flaky"].map(|name| format!("panel/test/{name}_test.dart"));
        for file in &files {
            root.write(file, "");
        }
        root.write(
            "harness/test-rules.toml",
            fs::read_to_string(Context::new().root.join("harness/test-rules.toml"))
                .unwrap()
                .split("[[core]]")
                .next()
                .unwrap(),
        );
        root.write("harness/quarantine.toml", "");
        root.git(&["add", "."]);
        root.commit("start");
        let base = root.git(&["rev-parse", "HEAD"]).trim().to_owned();

        // What the last night recorded, on its branch.
        let night = "2026-12-30".parse().unwrap();
        let history = root.dir(".xtask/history");
        let lines = files
            .iter()
            .map(|file| {
                let ran = BTreeMap::from([("panel/lib/a.dart".to_owned(), vec![1])]);
                (file.clone(), ran)
            })
            .collect();
        History::Checkout(&history)
            .save_lines(night, &lines)
            .unwrap();
        root.git(&["checkout", "--quiet", "--orphan", "history"]);
        root.git(&["--work-tree=.xtask/history", "add", "--all"]);
        root.git(&["commit", "--quiet", "-m", "night"]);
        // Only GitHub has it, as on a machine that never asked for it.
        root.git(&["branch", "test-history"]);
        let origin = root.path("").display().to_string();
        root.git(&["remote", "add", "origin", &origin]);
        root.git(&["checkout", "--quiet", "--force", "--detach", &base]);

        root.write("panel/lib/a.dart", "new\n");
        let commit = snapshot(&root.ctx).unwrap();
        root.git(&["checkout", "--quiet", "--force", &commit]);
        let wish = Wish {
            worktree: root.path(""),
            commit: commit.clone(),
            base: base.clone(),
            served: false,
        };
        let [commit, base]: [&'static str; 2] =
            [commit, base].map(|it| &*Box::leak(it.into_boxed_str()));
        let mut runs = Fake {
            fails: vec![
                (commit, "panel/test/broken_test.dart"),
                (commit, "panel/test/broken_before_test.dart"),
                (base, "panel/test/broken_before_test.dart"),
            ],
            flaky: Some("panel/test/flaky_test.dart"),
            ran: Vec::new(),
        };

        serve(&root.ctx, &wish, &mut runs).unwrap();

        assert_eq!(runs.ran, [commit, commit, base]);
        assert_eq!(
            fs::read_to_string(root.path(NEWS)).unwrap(),
            "  panel/test/broken_test.dart > it\n"
        );
        assert_eq!(
            open_failures::units(&root.ctx, Part::Panel).unwrap(),
            BTreeSet::from(["panel/test/broken_test.dart".to_owned()])
        );
        tell_news(&root.ctx).unwrap();
        assert!(!root.path(NEWS).exists(), "told once");
    }
}
