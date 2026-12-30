//! Limits on heavy work: machine wide ones shared by every worktree, and turns the threads of one
//! xtask take.

mod queue;
pub mod study;
mod usage;

use std::collections::BTreeMap;
use std::fs::{File, OpenOptions, TryLockError};
use std::io::{Read as _, Seek as _, Write as _};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use anyhow::{Context as _, Result, bail};
use serde::{Deserialize, Serialize};

use self::queue::Place;
use self::usage::GradleTasks;
use self::usage::{Sampler, Turn};
use crate::process;

pub(crate) const HEAVY_LOCK: &str = "/tmp/typewriter-heavy.lock";
/// How often a waiter tries the lock again; polling instead of blocking lets it see an interrupt.
/// Only the run at the front tries it, so the poll is how long the machine idles between builds.
/// A worktree from before the queue looks every 500 ms, so it wins the lock less often than the front.
pub(crate) const LOCK_POLL: Duration = Duration::from_millis(100);

/// Set by `cargo xtask heavy` for its child, which runs while the heavy lock is held.
pub const HELD_BY_PARENT: &str = "TYPEWRITER_HEAVY_LOCK_HELD";

/// Held around compiles (Gradle, Cargo, Flutter tests), so only one heavy build runs on the
/// machine at a time, whichever worktree starts it. Waiting runs are served in the order they
/// came ([`queue`]). A run with several heavy steps takes the lock for each in turn, from the back of
/// the line, so another run waits for at most one step of each run ahead of it. Released on drop,
/// which adds the turn to the history ([`usage`], [`history`]).
pub struct HeavyLock {
    file: File,
    sampler: Option<Sampler>,
    since: Instant,
    turn: Turn,
    history: Option<PathBuf>,
}

impl HeavyLock {
    /// Takes the lock, waiting for whoever holds it. `holder` says who is waiting, so the
    /// message names the step that queues. The history keeps it for good, so it never holds what a
    /// user typed. Gives up when the harness is interrupted.
    pub fn acquire(holder: &str) -> Result<Self> {
        Self::acquire_at(Path::new(HEAVY_LOCK), holder)
    }

    /// The lock at `path`; tests pass a temp file so they never queue behind real builds.
    pub fn acquire_at(path: &Path, holder: &str) -> Result<Self> {
        Self::acquire_under(path, holder, std::env::var_os(HELD_BY_PARENT).is_some())
    }

    /// [`Self::acquire_at`], where `inside_heavy` says whether a `cargo xtask heavy` parent holds
    /// the machine's heavy lock. flock is per open file, so a nested acquire of that lock would
    /// wait on its own parent forever and is refused; every other lock, such as a test's temp
    /// file, is taken as usual.
    fn acquire_under(path: &Path, holder: &str, inside_heavy: bool) -> Result<Self> {
        if inside_heavy && path == Path::new(HEAVY_LOCK) {
            bail!(
                "{holder}: runs inside `cargo xtask heavy`, which already holds the heavy lock; \
                 run it directly"
            );
        }
        let queued = Instant::now();
        let queued_at_secs = now_secs();
        let mut file = open_lock(path)?;
        let mut announced = None;
        let place = Place::join(&path.with_extension("queue"))?;
        // Asked first, so a run that was interrupted never starts its next step.
        while !(still_wanted()? && place.is_next()? && try_lock(&file, path)?) {
            if announced.is_none_or(|last: Instant| last.elapsed() >= Duration::from_secs(60)) {
                let message = waiting_message(Holder::read(&mut file), now_secs());
                let ahead = place.ahead()?;
                eprintln!("{holder}: {message} · {ahead} queued ahead · keep this ticket");
                announced = Some(Instant::now());
            }
            thread::sleep(LOCK_POLL);
        }
        drop(place);
        let current = Holder::current(holder);
        current.claim(&mut file)?;
        Ok(Self {
            file,
            sampler: Some(Sampler::start()),
            since: Instant::now(),
            turn: Turn {
                name: current.name,
                run_id: Some(study::run_id().to_owned()),
                worktree: current.worktree,
                queued_at_secs,
                queued_millis: millis(queued.elapsed()),
                held_millis: 0,
                passed: None,
                parts: BTreeMap::new(),
                gradle: None,
                cargo_compiles: None,
                memory: None,
            },
            history: history(path),
        })
    }

    /// How long this turn waited.
    pub fn queued(&self) -> Duration {
        Duration::from_millis(self.turn.queued_millis)
    }

    /// Records whether the work under the lock passed.
    pub fn record_outcome(&mut self, passed: bool) {
        self.turn.passed = Some(passed);
    }

    /// Records that `part` of the work took `time`, on top of what it already took.
    pub fn record_part(&mut self, part: &str, time: Duration) {
        *self.turn.parts.entry(part.to_owned()).or_default() += millis(time);
    }

    /// Keep aggregate build signals, never log lines or package names.
    pub fn record_build(&mut self, log: &str) {
        self.turn.gradle = GradleTasks::of(log);
        if matches!(
            self.turn.name.as_str(),
            "backend:test" | "backend:lint" | "backend:support" | "xtask:test" | "xtask:lint"
        ) {
            self.turn.cargo_compiles = Some(usage::cargo_compiles(log));
        }
    }
}

impl Drop for HeavyLock {
    fn drop(&mut self) {
        self.turn.held_millis = millis(self.since.elapsed());
        self.turn.memory = self.sampler.take().and_then(Sampler::stop);
        // The history never decides whether a build passed.
        if let Some(history) = &self.history
            && let Err(error) = self.turn.append(history)
        {
            eprintln!("xtask: this turn is missing from the heavy history: {error:#}");
        }
        // No one holds it from here, so no waiter names this run.
        let _ = self.file.set_len(0);
    }
}

/// Where the turns of the lock at `path` are kept: for the machine's lock in the user's state
/// folder, which outlives worktrees and restarts, and beside any other lock. None without a home.
fn history(path: &Path) -> Option<PathBuf> {
    if path != Path::new(HEAVY_LOCK) {
        return Some(path.with_extension("jsonl"));
    }
    std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .filter(|state| state.is_absolute())
        .or_else(|| Some(PathBuf::from(std::env::var_os("HOME")?).join(".local/state")))
        .map(|state| state.join("typewriter/heavy.jsonl"))
}

pub(crate) fn millis(time: Duration) -> u64 {
    u64::try_from(time.as_millis()).unwrap_or(u64::MAX)
}

/// A turn for one Gradle run in `services`, held for as long as the run lasts. One xtask runs a
/// generator's Gradle beside the stack's Gradle build ([`crate::stack::spec::Generation`]); two
/// Gradle runs in one project would build the same modules into the same outputs and wait on each
/// other's locks, so they take turns. Across processes the heavy lock keeps them apart.
/// Fails when the harness was interrupted while it waited, so no Gradle starts after an interrupt.
pub fn services_gradle_turn() -> Result<MutexGuard<'static, ()>> {
    static TURN: Mutex<()> = Mutex::new(());
    // A run that panicked holds no Gradle any more.
    let turn = TURN.lock().unwrap_or_else(PoisonError::into_inner);
    if process::interrupted() {
        bail!("interrupted while waiting for the other Gradle run");
    }
    Ok(turn)
}

/// One of a fixed number of machine wide end to end slots, so ten agents cannot start ten stacks
/// at once. There is one slot per 8 GB of memory unless `TYPEWRITER_E2E_SLOTS` says otherwise.
/// Each slot file records its holder, so a waiting run says who it waits for. Released on drop.
pub struct E2eSlot {
    _file: File,
}

impl E2eSlot {
    /// Takes the first free slot for the stack of `worktree`, waiting until one frees up. Gives
    /// up when the harness is interrupted.
    pub fn acquire(worktree: &Path) -> Result<Self> {
        let slots = std::env::var("TYPEWRITER_E2E_SLOTS")
            .ok()
            .and_then(|value| value.parse::<usize>().ok())
            .unwrap_or_else(|| (total_memory_gb() / 8).max(1));
        let mut files = Vec::with_capacity(slots);
        for index in 0..slots {
            let path = PathBuf::from(format!("/tmp/typewriter-e2e-{index}.lock"));
            let file = open_lock(&path)?;
            files.push((path, file));
        }
        let mut announced = false;
        loop {
            for index in 0..files.len() {
                let (path, file) = &files[index];
                if try_lock(file, path)? {
                    let (_, mut file) = files.swap_remove(index);
                    Holder {
                        worktree: worktree.to_path_buf(),
                        ..Holder::current("stack")
                    }
                    .claim(&mut file)?;
                    return Ok(Self { _file: file });
                }
            }
            if !announced {
                let now = now_secs();
                for (path, file) in &mut files {
                    let message = waiting_message(Holder::read(file), now);
                    eprintln!("stack: {} is held; {message}", path.display());
                }
                eprintln!("stack: waiting for an end to end slot");
                announced = true;
            }
            still_wanted()?;
            thread::sleep(LOCK_POLL);
        }
    }
}

/// Who holds a machine wide lock, written into its file once it is taken. HeavyLock and E2eSlot
/// share it, so a waiter can say who it waits for. The next holder rewrites it.
#[derive(Debug, PartialEq, Serialize, Deserialize)]
struct Holder {
    name: String,
    worktree: PathBuf,
    pid: u32,
    started_at_secs: u64,
}

impl Holder {
    /// This process in this worktree, holding from now on.
    fn current(name: &str) -> Self {
        Self {
            name: name.to_owned(),
            worktree: crate::Context::new().root,
            pid: std::process::id(),
            started_at_secs: now_secs(),
        }
    }

    /// Writes this holder into a lock file the caller has just locked.
    fn claim(&self, file: &mut File) -> Result<()> {
        file.set_len(0)?;
        file.rewind()?;
        serde_json::to_writer(&mut *file, self)?;
        file.flush()?;
        Ok(())
    }

    /// The holder in a lock file, None when it is empty or unreadable.
    fn read(file: &mut File) -> Option<Self> {
        let mut text = String::new();
        file.rewind().ok()?;
        file.read_to_string(&mut text).ok()?;
        serde_json::from_str(&text).ok()
    }
}

/// `waiting for "e2e panel" in features-test-review (pid 4121, 3m 10s)`. An empty or unreadable
/// record, as in the moment between taking a lock and writing it, gives the generic message.
fn waiting_message(holder: Option<Holder>, now: u64) -> String {
    let Some(holder) = holder else {
        return "waiting for another heavy build".to_owned();
    };
    let worktree = holder.worktree.file_name().map_or_else(
        || holder.worktree.display().to_string(),
        |name| name.to_string_lossy().into_owned(),
    );
    let held = now.saturating_sub(holder.started_at_secs);
    let elapsed = match (held / 3600, held / 60 % 60, held % 60) {
        (0, 0, seconds) => format!("{seconds}s"),
        (0, minutes, seconds) => format!("{minutes}m {seconds}s"),
        (hours, minutes, _) => format!("{hours}h {minutes}m"),
    };
    format!(
        "waiting for \"{}\" in {worktree} (pid {}, {elapsed})",
        holder.name, holder.pid
    )
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |since| since.as_secs())
}

/// A lock file, created when missing and kept intact, so a waiter can read its holder.
fn open_lock(path: &Path) -> Result<File> {
    OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(path)
        .with_context(|| format!("cannot open {}", path.display()))
}

/// Whether `file` is now locked by this process.
pub(crate) fn try_lock(file: &File, path: &Path) -> Result<bool> {
    match file.try_lock() {
        Ok(()) => Ok(true),
        Err(TryLockError::WouldBlock) => Ok(false),
        Err(TryLockError::Error(error)) => {
            Err(error).with_context(|| format!("cannot lock {}", path.display()))
        }
    }
}

/// True, or a failure when the harness was interrupted.
pub(crate) fn still_wanted() -> Result<bool> {
    if process::interrupted() {
        bail!("interrupted while waiting for a lock");
    }
    Ok(true)
}

/// Total physical memory, rounded down to whole gigabytes; 8 when it cannot be read.
fn total_memory_gb() -> usize {
    let bytes = if cfg!(target_os = "macos") {
        std::process::Command::new("sysctl")
            .args(["-n", "hw.memsize"])
            .output()
            .ok()
            .and_then(|output| String::from_utf8(output.stdout).ok())
            .and_then(|text| text.trim().parse::<u64>().ok())
    } else {
        std::fs::read_to_string("/proc/meminfo")
            .ok()
            .and_then(|text| {
                text.lines()
                    .find_map(|line| line.strip_prefix("MemTotal:"))
                    .and_then(|rest| {
                        rest.trim()
                            .trim_end_matches("kB")
                            .trim()
                            .parse::<u64>()
                            .ok()
                    })
                    .map(|kilobytes| kilobytes * 1024)
            })
    };
    bytes.map_or(8, |bytes| (bytes >> 30) as usize)
}

#[cfg(test)]
mod tests {
    use std::io::{BufRead as _, BufReader};
    use std::process::{Child, Command, Stdio};
    use std::sync::mpsc;

    use super::*;

    /// Tells the copy of this test binary [`run_of`] starts what to do: `<lock> <name> <steps>`.
    const RUN: &str = "TYPEWRITER_LOCK_TEST_RUN";

    /// Another xtask run, `name`, that takes the lock at `path` for each of its `steps`, as the heavy
    /// steps of one check do. Each writes `name` to `<path>.order` once it holds the lock. Returns
    /// once the run waits.
    fn run_of(path: &Path, name: &str, steps: usize) -> Child {
        let mut run = Command::new(std::env::current_exe().unwrap())
            .args(["--exact", "lock::tests::one_run", "--nocapture"])
            .env(RUN, format!("{} {name} {steps}", path.display()))
            .env_remove(HELD_BY_PARENT)
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let mut said = BufReader::new(run.stderr.take().unwrap());
        let mut line = String::new();
        while !line.contains("waiting for") {
            line.clear();
            assert_ne!(said.read_line(&mut line).unwrap(), 0, "{name} never waited");
        }
        // Kept open and drained, so the run never writes into a closed pipe.
        thread::spawn(move || std::io::copy(&mut said, &mut std::io::sink()));
        run
    }

    /// The process [`run_of`] starts; as a test of its own it has nothing to do.
    #[test]
    fn one_run() {
        let Ok(run) = std::env::var(RUN) else { return };
        let [path, name, steps] = run.split(' ').collect::<Vec<_>>()[..] else {
            panic!("{run}")
        };
        let path = Path::new(path);
        for _ in 0..steps.parse().unwrap() {
            let _held = HeavyLock::acquire_at(path, name).unwrap();
            let mut order = OpenOptions::new()
                .create(true)
                .append(true)
                .open(path.with_extension("order"))
                .unwrap();
            writeln!(order, "{name}").unwrap();
        }
    }

    #[test]
    fn a_run_with_one_step_waits_for_at_most_one_step_of_a_run_with_many() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        let held = HeavyLock::acquire_at(&path, "first").unwrap();
        let mut runs = [run_of(&path, "many", 12), run_of(&path, "one", 1)];

        drop(held);

        for run in &mut runs {
            assert!(run.wait().unwrap().success());
        }
        let order = std::fs::read_to_string(path.with_extension("order")).unwrap();
        let turn = order.lines().position(|name| name == "one").unwrap();
        assert!(turn <= 1, "{order}");
    }

    #[test]
    fn inside_cargo_xtask_heavy_only_the_machine_heavy_lock_is_refused() {
        let dir = tempfile::tempdir().unwrap();
        let temp = HeavyLock::acquire_under(&dir.path().join("heavy.lock"), "test", true);
        assert!(temp.is_ok(), "a test's own lock is taken inside heavy");
        let nested = HeavyLock::acquire_under(Path::new(HEAVY_LOCK), "build", true)
            .err()
            .expect("the heavy lock the parent holds is refused");
        assert!(
            nested.to_string().contains("already holds the heavy lock"),
            "{nested}"
        );
    }

    #[test]
    fn a_second_heavy_build_waits_until_the_first_releases() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        let first = HeavyLock::acquire_at(&path, "first").unwrap();
        let (sender, received) = mpsc::channel();
        let waiter = thread::spawn({
            let path = path.clone();
            move || {
                let _second = HeavyLock::acquire_at(&path, "second").unwrap();
                sender.send(()).unwrap();
            }
        });
        assert!(received.recv_timeout(Duration::from_secs(1)).is_err());
        drop(first);
        assert!(received.recv_timeout(Duration::from_secs(5)).is_ok());
        waiter.join().unwrap();
    }

    #[test]
    fn each_turn_adds_what_it_cost_to_the_history() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        let mut first = HeavyLock::acquire_at(&path, "e2e game").unwrap();
        first.record_part("build", Duration::from_secs(2));
        first.record_part("scenarios", Duration::from_secs(3));
        first.record_outcome(true);
        let second = thread::spawn({
            let path = path.clone();
            move || drop(HeavyLock::acquire_at(&path, "panel:app").unwrap())
        });
        let line = path.with_extension("queue");
        while std::fs::read_dir(&line).unwrap().next().is_none() {
            thread::sleep(Duration::from_millis(10));
        }
        thread::sleep(Duration::from_millis(300));
        drop(first);
        second.join().unwrap();

        let history = std::fs::read_to_string(path.with_extension("jsonl")).unwrap();
        let turns: Vec<Turn> = history
            .lines()
            .map(|line| serde_json::from_str(line).unwrap())
            .collect();

        let [first, second] = &turns[..] else {
            panic!("{history}")
        };
        assert_eq!(
            (first.name.as_str(), first.passed),
            ("e2e game", Some(true))
        );
        assert_eq!(first.parts["build"], 2_000);
        assert_eq!(first.parts["scenarios"], 3_000);
        assert!(first.held_millis >= 300, "{history}");
        assert_eq!(second.name, "panel:app");
        assert!(second.queued_millis >= 200, "{history}");
        if cfg!(target_os = "linux") {
            let memory = first.memory.unwrap();
            assert!(memory.lowest_available_mb.is_some_and(|mb| mb > 0));
            assert!(memory.peak_resident_mb.is_some_and(|mb| mb > 0));
        }
    }

    #[test]
    fn a_waiter_names_the_holder_its_worktree_and_how_long_it_has_held() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        let _held = HeavyLock::acquire_at(&path, "e2e panel").unwrap();
        let mut waiter = open_lock(&path).unwrap();
        let holder = Holder::read(&mut waiter).unwrap();
        let worktree = crate::Context::new().root;
        let worktree = worktree.file_name().unwrap().to_string_lossy();
        let pid = std::process::id();

        let message = waiting_message(Some(holder), now_secs() + 190);

        assert!(
            message.starts_with(&format!(
                "waiting for \"e2e panel\" in {worktree} (pid {pid}, 3m 1"
            )),
            "{message}"
        );
    }

    #[test]
    fn a_waiter_without_a_readable_holder_gives_the_generic_message() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        std::fs::write(&path, "/worktrees/old-plain-line\n").unwrap();
        let mut waiter = open_lock(&path).unwrap();

        let message = waiting_message(Holder::read(&mut waiter), now_secs());

        assert_eq!(message, "waiting for another heavy build");
    }
}
