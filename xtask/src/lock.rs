//! Limits on heavy work: machine wide ones shared by every worktree, and turns the threads of one
//! xtask take.

mod admission;
mod queue;
mod room;
mod running;
mod usage;

use std::collections::{BTreeMap, HashMap};
use std::fs::{File, OpenOptions, TryLockError};
use std::io::{Read as _, Seek as _, Write as _};
use std::path::{Path, PathBuf};
use std::sync::{LazyLock, Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use anyhow::{Context as _, Result, bail};
use serde::{Deserialize, Serialize};

use self::admission::{Machine, Need, Started};
use self::queue::{Place, Waiting};
use self::room::Daemon;
use self::running::{Entry, Running};
use self::usage::GradleTasks;
use self::usage::{Sampler, Turn};
use crate::process;

pub(crate) const HEAVY_LOCK: &str = "/tmp/typewriter-heavy.lock";
/// How often a waiter looks again; polling instead of blocking lets it see an interrupt.
pub(crate) const LOCK_POLL: Duration = Duration::from_millis(100);

/// Set by `cargo xtask try` for its child, which runs during its turn.
pub const HELD_BY_PARENT: &str = "TYPEWRITER_HEAVY_LOCK_HELD";

/// How long a run waits on a machine that runs nothing else and still has too little memory for it.
const STARVED: Duration = Duration::from_secs(15 * 60);

/// How long a run waits before it asks idle Gradle daemons to end, and before it asks again.
const MAKE_ROOM: Duration = Duration::from_secs(5);

/// Held around compiles and tests (Gradle, Cargo, Flutter). Runs of different worktrees go side by side as
/// long as the machine's memory holds them, and its cores do not slow them all down. What a run needs
/// follows from its earlier turns ([`usage::need`]), and who starts from [`admission::next`]: first come,
/// first served. Two commands in one worktree never run together, since they write the same outputs. A run
/// with several heavy steps takes a turn for each, from the back of the line. Over on drop, which adds the
/// turn to the history.
///
/// An xtask from before this takes the lock file for itself. Turns share that lock, so none ever runs
/// beside such a build.
pub struct HeavyTurn {
    _file: File,
    _running: Running,
    sampler: Option<Sampler>,
    since: Instant,
    turn: Turn,
    history: Option<PathBuf>,
}

/// Where the turns of the lock at `path` keep who waits, who runs and who decides.
fn line_of(path: &Path) -> PathBuf {
    path.with_extension("queue")
}

fn running_of(path: &Path) -> PathBuf {
    path.with_extension("running")
}

impl HeavyTurn {
    /// Waits for its turn. `holder` names the step, so the others can say what they wait for. The history
    /// keeps it for good, so it never holds what a user typed. Gives up when the harness is interrupted.
    pub fn acquire(holder: &str) -> Result<Self> {
        Self::acquire_at(Path::new(HEAVY_LOCK), holder)
    }

    /// A turn of the lock at `path`; tests pass a temp file so they never queue behind real builds.
    pub fn acquire_at(path: &Path, holder: &str) -> Result<Self> {
        Self::acquire_under(path, holder, std::env::var_os(HELD_BY_PARENT).is_some())
    }

    /// [`Self::acquire_at`], where `inside_turn` says whether a `cargo xtask try` parent has a turn of this
    /// machine. A nested one could wait for its own parent for ever and is refused; every other lock, such
    /// as a test's temp file, is taken as usual.
    fn acquire_under(path: &Path, holder: &str, inside_turn: bool) -> Result<Self> {
        if inside_turn && path == Path::new(HEAVY_LOCK) {
            bail!(
                "{holder}: runs inside `cargo xtask try`, which already has a turn; run it directly"
            );
        }
        let queued = Instant::now();
        let queued_at_secs = now_secs();
        let need = need_of(path, holder);
        let mut file = open_lock(path)?;
        let decides = open_lock(&path.with_extension("admission"))?;
        let mut announced: Option<Instant> = None;
        let mut starved: Option<Instant> = None;
        let mut made_room = Instant::now();
        let ctx = crate::Context::new();
        let place = Place::join(&line_of(path), &waiting(need))?;
        let running = loop {
            // Asked first, so a run that was interrupted never starts its next step.
            still_wanted()?;
            decides.lock()?;
            let (line, own) = place.line()?;
            let started = running::all(&running_of(path))?;
            let machine = machine_of(path);
            let daemons = daemons_of(path);
            let may_start = who_starts(&line, &started, &machine, &daemons) == Some(own);
            // Asked also without room to start: a build from before is no idle machine.
            let shares = try_share(&file, path)?;
            if may_start && shares {
                let holder = Holder::current(holder);
                let running = Running::register(&running_of(path), holder, need)?;
                drop(place);
                decides.unlock()?;
                break running;
            }
            if shares {
                file.unlock()?;
            }
            // Nothing starts meanwhile, so an idle daemon stays idle until it ends.
            if !may_start && made_room.elapsed() >= MAKE_ROOM {
                made_room = Instant::now();
                let mut spared: Vec<PathBuf> = started
                    .iter()
                    .map(|(entry, _)| entry.holder.worktree.clone())
                    .collect();
                spared.push(ctx.root.clone());
                let roomier = Machine {
                    available_mb: machine.available_mb
                        + daemons
                            .iter()
                            .filter(|it| !spared.iter().any(|root| it.folder.starts_with(root)))
                            .map(|it| it.holds_mb)
                            .sum::<u64>(),
                    ..machine
                };
                if who_starts(&line, &started, &roomier, &daemons) == Some(own)
                    && let Err(error) = room::make(&ctx, &spared)
                {
                    eprintln!("{holder}: cannot end idle Gradle daemons: {error:#}");
                }
            }
            decides.unlock()?;
            let idle = own == 0 && started.is_empty() && shares;
            starved = idle.then(|| starved.unwrap_or_else(Instant::now));
            if starved.is_some_and(|since| since.elapsed() >= STARVED) {
                bail!("{}", short_of_memory(holder, need, &machine));
            }
            if announced.is_none_or(|last| last.elapsed() >= Duration::from_secs(60)) {
                let message = if idle {
                    short_of_memory(holder, need, &machine)
                } else {
                    let holders = match Holder::read(&mut file) {
                        Some(old) => vec![old],
                        None => started.into_iter().map(|(entry, _)| entry.holder).collect(),
                    };
                    let message = waiting_message(&holders, now_secs());
                    format!("{holder}: {message} · {own} queued ahead · keep this ticket")
                };
                eprintln!("{message}");
                announced = Some(Instant::now());
            }
            thread::sleep(LOCK_POLL);
        };
        let mut turn = Self::started(path, file, running, holder);
        turn.turn.queued_at_secs = queued_at_secs;
        turn.turn.queued_millis = millis(queued.elapsed());
        Ok(turn)
    }

    /// A turn for work nobody waits for: only when it fits now and no run stands in the line, and without
    /// ever standing there itself. Whoever has it gives it up when [`is_wanted`].
    pub fn in_spare_time(holder: &str) -> Result<Option<Self>> {
        Self::in_spare_time_at(Path::new(HEAVY_LOCK), holder)
    }

    fn in_spare_time_at(path: &Path, holder: &str) -> Result<Option<Self>> {
        let need = need_of(path, holder);
        let file = open_lock(path)?;
        let decides = open_lock(&path.with_extension("admission"))?;
        decides.lock()?;
        let started = running::all(&running_of(path))?;
        let line = [Some(waiting(need))];
        let fits = who_starts(&line, &started, &machine_of(path), &daemons_of(path)) == Some(0);
        if !fits || queue::anybody_waits(&line_of(path))? || !try_share(&file, path)? {
            return Ok(None);
        }
        let running = Running::register(&running_of(path), Holder::current(holder), need)?;
        Ok(Some(Self::started(path, file, running, holder)))
    }

    fn started(path: &Path, file: File, running: Running, holder: &str) -> Self {
        let current = Holder::current(holder);
        Self {
            _file: file,
            _running: running.clone(),
            sampler: Some(Sampler::start(running, current.worktree.clone())),
            since: Instant::now(),
            turn: Turn {
                name: current.name,
                run_id: Some(run_id().to_owned()),
                worktree: current.worktree,
                queued_at_secs: current.started_at_secs,
                queued_millis: 0,
                held_millis: 0,
                passed: None,
                parts: BTreeMap::new(),
                gradle: None,
                cargo_compiles: None,
                memory: None,
                used: None,
            },
            history: history(path),
        }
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

impl Drop for HeavyTurn {
    fn drop(&mut self) {
        self.turn.held_millis = millis(self.since.elapsed());
        if let Some((memory, used)) = self.sampler.take().and_then(Sampler::stop) {
            self.turn.memory = Some(memory);
            self.turn.used = used;
        }
        // The history never decides whether a build passed.
        if let Some(history) = &self.history
            && let Err(error) = self.turn.append(history)
        {
            eprintln!("xtask: this turn is missing from the heavy history: {error:#}");
        }
    }
}

/// This process in the line.
fn waiting(need: Need) -> Waiting {
    Waiting {
        need,
        worktree: crate::Context::new().root,
        process: std::process::id(),
        since_secs: now_secs(),
    }
}

/// The place in `line` of the run that may start now, if any. A run whose worktree is at work already holds
/// up nobody else.
fn who_starts(
    line: &[Option<Waiting>],
    started: &[(Entry, Started)],
    machine: &Machine,
    daemons: &[Daemon],
) -> Option<usize> {
    let elsewhere = |it: &Waiting| {
        started.iter().all(|(entry, _)| {
            entry.holder.worktree != it.worktree || entry.holder.pid == it.process
        })
    };
    let free: Vec<usize> = (0..line.len())
        .filter(|at| line[*at].as_ref().is_none_or(elsewhere))
        .collect();
    let worktrees: Vec<PathBuf> = line
        .iter()
        .flatten()
        .map(|it| it.worktree.clone())
        .collect();
    let kept: HashMap<PathBuf, u64> = room::kept(daemons, &worktrees);
    let needs: Vec<_> = free
        .iter()
        .map(|at| {
            line[*at].as_ref().map(|it| Need {
                memory_mb: it.need.memory_mb.saturating_sub(kept[&it.worktree]),
                ..it.need
            })
        })
        .collect();
    let runs: Vec<_> = started.iter().map(|(_, started)| *started).collect();
    let since = free
        .first()
        .and_then(|at| Some(line[*at].as_ref()?.since_secs));
    let waited = since.map_or(Duration::ZERO, |since| {
        Duration::from_secs(now_secs().saturating_sub(since))
    });
    admission::next(&needs, waited, &runs, machine).map(|at| free[at])
}

fn short_of_memory(holder: &str, need: Need, machine: &Machine) -> String {
    let gb = |mb: u64| mb as f64 / 1024.0;
    // Alone it may start with this, whatever it needs.
    let wants = gb(need.memory_mb.min(admission::KEPT_FREE_MB));
    format!(
        "{holder}: needs {wants:.1} GB beside the {:.0} GB that stay free, and only {:.1} GB is available \
         while nothing else runs here. Close something, or tell the user",
        gb(admission::KEPT_FREE_MB),
        gb(machine.available_mb)
    )
}

/// Names this process in the history, so its turns can be told from another's.
fn run_id() -> &'static str {
    static ID: LazyLock<String> = LazyLock::new(|| {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |since| since.as_nanos());
        format!("{}-{now}", std::process::id())
    });
    &ID
}

/// Whether a run waits for the machine, or it has too little memory left.
pub fn is_wanted() -> Result<bool> {
    is_wanted_at(Path::new(HEAVY_LOCK))
}

fn is_wanted_at(path: &Path) -> Result<bool> {
    Ok(queue::anybody_waits(&line_of(path))?
        || machine_of(path).available_mb < admission::KEPT_FREE_MB)
}

/// The Gradle daemons of the machine, or none for a test's lock.
fn daemons_of(path: &Path) -> Vec<Daemon> {
    match path == Path::new(HEAVY_LOCK) {
        true => usage::daemons(),
        false => Vec::new(),
    }
}

/// The machine a turn of the lock at `path` starts on. It has no bounds for a runner of CI, which runs one
/// job, nor for a test's lock, which has nothing to do with this machine's memory.
fn machine_of(path: &Path) -> Machine {
    let boundless = Machine {
        total_mb: u64::MAX / 1024,
        available_mb: u64::MAX / 1024,
        cores: usage::cores(),
    };
    (path == Path::new(HEAVY_LOCK) && std::env::var_os("CI").is_none())
        .then(Machine::now)
        .flatten()
        .unwrap_or(boundless)
}

fn need_of(path: &Path, holder: &str) -> Need {
    history(path)
        .and_then(|history| usage::need(&history, holder))
        .unwrap_or_else(|| Need::assumed(&machine_of(path)))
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
/// other's locks, so they take turns. Across processes the heavy turn keeps them apart.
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
                    let holder: Vec<Holder> = Holder::read(file).into_iter().collect();
                    let message = waiting_message(&holder, now);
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

/// Who holds a machine wide lock, written into its file once it is taken. A waiter says
/// with it who it waits for. The next holder rewrites it.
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

/// `waiting for "e2e panel" in features-test-review (pid 4121, 3m 10s)`, with every run it waits for.
/// Nobody known, as in the moment between taking a lock and writing it, gives the generic message.
fn waiting_message(holders: &[Holder], now: u64) -> String {
    if holders.is_empty() {
        return "waiting for another heavy build".to_owned();
    }
    let holders: Vec<String> = holders.iter().map(|it| shown(it, now)).collect();
    format!("waiting for {}", holders.join(" and "))
}

fn shown(holder: &Holder, now: u64) -> String {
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
        "\"{}\" in {worktree} (pid {}, {elapsed})",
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

/// Whether this process now shares the lock of `file`: nobody has it alone.
fn try_share(file: &File, path: &Path) -> Result<bool> {
    match file.try_lock_shared() {
        Ok(()) => Ok(true),
        Err(TryLockError::WouldBlock) => Ok(false),
        Err(TryLockError::Error(error)) => {
            Err(error).with_context(|| format!("cannot lock {}", path.display()))
        }
    }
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
            let _held = HeavyTurn::acquire_at(path, name).unwrap();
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
        let held = HeavyTurn::acquire_at(&path, "first").unwrap();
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
    fn inside_cargo_xtask_try_only_the_machine_s_turn_is_refused() {
        let dir = tempfile::tempdir().unwrap();
        let temp = HeavyTurn::acquire_under(&dir.path().join("heavy.lock"), "test", true);
        assert!(temp.is_ok(), "a test's own lock is taken inside a turn");
        let nested = HeavyTurn::acquire_under(Path::new(HEAVY_LOCK), "build", true)
            .err()
            .expect("the heavy turn the parent holds is refused");
        assert!(
            nested.to_string().contains("already has a turn"),
            "{nested}"
        );
    }

    /// More cores than any machine has, so a run called this only runs alone.
    const ALONE: u64 = 1_000_000;

    #[test]
    fn a_second_build_that_needs_the_whole_machine_waits_until_the_first_releases() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        measured(&path, "second", ALONE);
        let first = HeavyTurn::acquire_at(&path, "first").unwrap();
        let (sender, received) = mpsc::channel();
        let waiter = thread::spawn({
            let path = path.clone();
            move || {
                let _second = HeavyTurn::acquire_at(&path, "second").unwrap();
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
        measured(&path, "panel:app", ALONE);
        let mut first = HeavyTurn::acquire_at(&path, "e2e game").unwrap();
        first.record_part("build", Duration::from_secs(2));
        first.record_part("scenarios", Duration::from_secs(3));
        first.record_outcome(true);
        let second = thread::spawn({
            let path = path.clone();
            move || drop(HeavyTurn::acquire_at(&path, "panel:app").unwrap())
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
            .skip(3)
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

    /// Three measured turns of a run called `name`, as an earlier xtask left them.
    fn measured(path: &Path, name: &str, cores: u64) {
        let mut turn = serde_json::json!({
            "name": name, "worktree": "/w", "queued_at_secs": 1, "queued_millis": 0, "held_millis": 60_000,
            "passed": true, "parts": {}, "used": { "memory_mb": 10, "cores": cores },
        });
        turn["run_id"] = serde_json::Value::Null;
        let mut history = OpenOptions::new()
            .create(true)
            .append(true)
            .open(path.with_extension("jsonl"))
            .unwrap();
        for _ in 0..3 {
            writeln!(history, "{turn}").unwrap();
        }
    }

    #[test]
    fn a_second_command_in_one_worktree_waits_and_lets_other_worktrees_pass() {
        let machine = Machine {
            total_mb: 32_000,
            available_mb: 28_000,
            cores: 16,
        };
        let need = Need {
            memory_mb: 1_000,
            cores: 1,
            millis: None,
        };
        let from = |worktree: &str, process| Waiting {
            need,
            worktree: PathBuf::from(worktree),
            process,
            since_secs: now_secs(),
        };
        let holder = Holder {
            name: "ready".to_owned(),
            worktree: PathBuf::from("/a"),
            pid: 1,
            started_at_secs: 0,
        };
        let run = Started {
            need,
            holds_mb: 0,
            since_millis: 0,
        };
        let started = [(Entry { holder, need }, run)];
        let second = Some(from("/a", 2));
        assert_eq!(
            who_starts(std::slice::from_ref(&second), &started, &machine, &[]),
            None
        );
        let line = [second, Some(from("/b", 3))];
        assert_eq!(who_starts(&line, &started, &machine, &[]), Some(1));
        // What its own daemon holds already is no longer asked of the machine.
        let own = Daemon {
            id: 9,
            folder: PathBuf::from("/b/services"),
            processes: vec![9],
            holds_mb: need.memory_mb,
        };
        let full = Machine {
            available_mb: admission::KEPT_FREE_MB + need.memory_mb,
            ..machine
        };
        assert_eq!(who_starts(&line, &started, &full, &[]), None);
        assert_eq!(who_starts(&line, &started, &full, &[own]), Some(1));
        // The steps of one command know each other.
        assert_eq!(
            who_starts(&[Some(from("/a", 1))], &started, &machine, &[]),
            Some(0)
        );
    }

    #[test]
    fn measured_runs_that_fit_run_side_by_side_and_never_beside_a_build_from_before() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        measured(&path, "small", 1);
        let first = HeavyTurn::acquire_at(&path, "small").unwrap();
        // Would wait for ever if the first had to end.
        let second = HeavyTurn::acquire_at(&path, "small").unwrap();

        let old = open_lock(&path).unwrap();
        assert!(
            !try_lock(&old, &path).unwrap(),
            "an old build waits for both"
        );
        drop(first);
        assert!(!try_lock(&old, &path).unwrap());
        drop(second);
        assert!(try_lock(&old, &path).unwrap());

        let mut waits = run_of(&path, "small", 1);
        thread::sleep(Duration::from_millis(300));
        assert!(
            waits.try_wait().unwrap().is_none(),
            "it waits for the old build"
        );
        drop(old);
        assert!(waits.wait().unwrap().success());
    }

    #[test]
    fn a_run_without_room_still_names_the_build_from_before_that_it_waits_for() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        measured(&path, "huge", ALONE);
        let old = open_lock(&path).unwrap();
        assert!(try_lock(&old, &path).unwrap());
        // Returns once the run says what it waits for, which it says nothing of on an idle machine.
        let mut waits = run_of(&path, "huge", 1);
        waits.kill().unwrap();
        waits.wait().unwrap();
        drop(old);
        // Another test that starts a process holds a copy of every open file until the program runs.
        let lock = open_lock(&path).unwrap();
        let free = (0..200).any(|_| {
            thread::sleep(Duration::from_millis(10));
            try_lock(&lock, &path).unwrap()
        });
        assert!(free, "it keeps no share");
    }

    #[test]
    fn work_for_spare_time_never_stands_in_line_and_learns_that_someone_does() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        measured(&path, "spare", ALONE);
        let first = HeavyTurn::acquire_at(&path, "first").unwrap();
        assert!(
            HeavyTurn::in_spare_time_at(&path, "spare")
                .unwrap()
                .is_none()
        );
        drop(first);

        let spare = HeavyTurn::in_spare_time_at(&path, "spare")
            .unwrap()
            .unwrap();
        assert!(!is_wanted_at(&path).unwrap());
        let mut waits = run_of(&path, "second", 1);
        assert!(is_wanted_at(&path).unwrap());
        drop(spare);
        assert!(waits.wait().unwrap().success());
    }

    #[test]
    fn a_waiter_names_the_holder_its_worktree_and_how_long_it_has_held() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        let _held = HeavyTurn::acquire_at(&path, "e2e panel").unwrap();
        let holder = running::all(&running_of(&path)).unwrap().remove(0).0.holder;
        let worktree = crate::Context::new().root;
        let worktree = worktree.file_name().unwrap().to_string_lossy();
        let pid = std::process::id();

        let message = waiting_message(&[holder], now_secs() + 190);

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

        let holder: Vec<Holder> = Holder::read(&mut waiter).into_iter().collect();
        let message = waiting_message(&holder, now_secs());

        assert_eq!(message, "waiting for another heavy build");
    }
}
