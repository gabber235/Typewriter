//! What a turn in a heavy turn cost: how long it queued, how long it ran and how much memory
//! it took. Every turn adds one line of JSON to a history that outlives the worktree.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::OpenOptions;
use std::io::{BufRead as _, BufReader, Write as _};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize};

use super::admission::{Machine, Need};
use super::room::Idle;
use super::running::Running;

/// How often memory is read; a shorter peak can be missed.
const SAMPLE: Duration = Duration::from_secs(1);

/// One turn in a heavy turn.
#[derive(Debug, PartialEq, Serialize, Deserialize)]
pub(super) struct Turn {
    pub name: String,
    pub run_id: Option<String>,
    pub worktree: PathBuf,
    pub queued_at_secs: u64,
    pub queued_millis: u64,
    pub held_millis: u64,
    /// Whether the work passed, where the holder says so.
    pub passed: Option<bool>,
    /// The named parts of the time held, in milliseconds: a game suite's `build` and `suite`, each a
    /// whole Gradle run, or the time the `scenarios` of a panel suite themselves took.
    pub parts: BTreeMap<String, u64>,
    /// For a step of the check graph that ran Gradle.
    pub gradle: Option<GradleTasks>,
    pub cargo_compiles: Option<usize>,
    #[serde(flatten)]
    pub memory: Option<Memory>,
    /// What the turn itself took of the machine, whatever ran beside it.
    #[serde(default)]
    pub used: Option<Used>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Used {
    pub memory_mb: u64,
    /// How much of that was the Gradle daemon.
    #[serde(default)]
    pub daemon_mb: u64,
    /// How many cores it kept busy on average.
    pub cores: u64,
}

/// How the name of every `cargo xtask try` starts.
pub const QUESTION: &str = "try ";

/// How many measured turns say what the next one needs.
const TURNS: usize = 10;
/// With fewer, the next one may well take more than any of them.
const FEW_TURNS: usize = 3;
/// The room above the memory those turns took, in percent, with enough turns and with few.
const MARGIN: u64 = 15;
const WIDE_MARGIN: u64 = 50;
/// The most of that room: a large run varies less for its size than a small one.
const MOST_MARGIN_MB: u64 = 2 * 1024;
/// The least a run is taken for: reading once a second can miss a short peak.
const LEAST_MB: u64 = 512;

/// What a run called `name` needs, by its last measured turns in `history`. None when there are none.
///
/// Every new question has a name nobody measured. It is taken for what the last questions took, with the
/// wide margin and without a time, since the next one may do something else entirely.
pub(super) fn need(history: &Path, name: &str) -> Option<Need> {
    let file = std::fs::File::open(history).ok()?;
    let turns: Vec<Turn> = BufReader::new(file)
        .lines()
        .map_while(Result::ok)
        // Written by an xtask that measured something else.
        .filter_map(|line| serde_json::from_str::<Turn>(&line).ok())
        .filter(|turn| turn.used.is_some())
        .collect();
    let own: Vec<&Turn> = turns.iter().filter(|turn| turn.name == name).collect();
    if !own.is_empty() || !name.starts_with(QUESTION) {
        return need_after(&own, MARGIN);
    }
    let questions: Vec<&Turn> = turns
        .iter()
        .filter(|turn| turn.name.starts_with(QUESTION))
        .collect();
    if questions.len() < FEW_TURNS {
        return None;
    }
    Some(Need {
        millis: None,
        ..need_after(&questions, WIDE_MARGIN)?
    })
}

/// What a run needs after the last of `turns`, with `margin` once there are enough of them.
fn need_after(turns: &[&Turn], margin: u64) -> Option<Need> {
    let last = &turns[turns.len().saturating_sub(TURNS)..];
    let mut memory: Vec<u64> = last
        .iter()
        .filter_map(|it| Some(it.used?.memory_mb))
        .collect();
    memory.sort_unstable();
    let largest = memory.pop()?;
    // One turn far above all others would make the next ten wait for memory they do not take, so the
    // second largest counts, but never less than the largest needs beyond what the machine keeps free.
    let memory_mb = if last.len() < FEW_TURNS {
        largest
    } else {
        memory.pop().unwrap_or(largest)
    };
    let uncovered_mb = largest.saturating_sub(super::admission::KEPT_FREE_MB);
    let margin = if last.len() < FEW_TURNS {
        WIDE_MARGIN
    } else {
        margin
    };
    // One that failed may have stopped early, so it only says what it had taken by then.
    let whole: Vec<&&Turn> = last.iter().filter(|it| it.passed != Some(false)).collect();
    let mut cores: Vec<u64> = whole.iter().filter_map(|it| Some(it.used?.cores)).collect();
    cores.sort_unstable();
    let millis = || whole.iter().map(|it| it.held_millis);
    let memory_mb = (memory_mb + (memory_mb * margin / 100).min(MOST_MARGIN_MB))
        .max(uncovered_mb)
        .max(LEAST_MB);
    Some(Need {
        memory_mb,
        peak_mb: largest.max(memory_mb),
        // The least, so nobody counts on more of a daemon than it takes over.
        daemon_mb: last
            .iter()
            .filter_map(|it| Some(it.used?.daemon_mb))
            .min()
            .unwrap_or(0),
        cores: cores.get(cores.len() / 2).copied().unwrap_or(1).max(1),
        millis: millis().min().zip(millis().max()),
    })
}

impl Turn {
    /// Adds this turn to `history`.
    pub(super) fn append(&self, history: &Path) -> Result<()> {
        if let Some(folder) = history.parent() {
            std::fs::create_dir_all(folder)?;
        }
        let line = format!("{}\n", serde_json::to_string(self)?);
        OpenOptions::new()
            .create(true)
            .append(true)
            .open(history)?
            .write_all(line.as_bytes())
            .with_context(|| format!("cannot write {}", history.display()))
    }
}

/// How Gradle got the outputs of its tasks, summed over the builds in a log.
#[derive(Debug, Default, Clone, PartialEq, Serialize, Deserialize)]
pub struct GradleTasks {
    pub(super) executed: u64,
    pub(super) from_cache: u64,
    pub(super) up_to_date: u64,
}

impl GradleTasks {
    /// Sums the `12 actionable tasks: 3 executed, 4 from cache, 5 up-to-date` lines of `log`, or
    /// none when no Gradle build finished in it.
    pub fn of(log: &str) -> Option<Self> {
        let mut sum = None;
        for line in log.lines() {
            let Some((_, counts)) = line
                .split_once(" actionable tasks: ")
                .or_else(|| line.split_once(" actionable task: "))
            else {
                continue;
            };
            let sum = sum.get_or_insert_with(Self::default);
            for count in counts.split(", ") {
                let Some((count, kind)) = count.split_once(' ') else {
                    continue;
                };
                let Ok(count) = count.parse::<u64>() else {
                    continue;
                };
                match kind.trim_end() {
                    "executed" => sum.executed += count,
                    "from cache" => sum.from_cache += count,
                    "up-to-date" => sum.up_to_date += count,
                    _ => {}
                }
            }
        }
        sum
    }
}

/// Memory over a turn, in megabytes. None where `/proc` is missing.
#[derive(Debug, Default, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub(super) struct Memory {
    /// The least memory the machine had available, whoever used the rest.
    pub lowest_available_mb: Option<u64>,
    /// The most this xtask and every process below it had resident together: pages they share
    /// count once for each, light steps beside the heavy one count too, and a daemon that left
    /// the process tree, such as Gradle's, does not.
    pub peak_resident_mb: Option<u64>,
    /// Host totals include daemons outside the child process group.
    pub peak_swap_mb: Option<u64>,
    pub peak_memory_stall_pct: Option<u64>,
    pub peak_io_stall_pct: Option<u64>,
}

impl Memory {
    fn sample(&mut self) {
        if let Some(info) = meminfo() {
            let available = memory_mb(&info, "MemAvailable:");
            self.lowest_available_mb = self.lowest_available_mb.into_iter().chain(available).min();
            if let (Some(total), Some(free)) = (
                memory_mb(&info, "SwapTotal:"),
                memory_mb(&info, "SwapFree:"),
            ) {
                self.peak_swap_mb = self.peak_swap_mb.max(Some(total.saturating_sub(free)));
            }
        }
        self.peak_memory_stall_pct = self
            .peak_memory_stall_pct
            .max(pressure("/proc/pressure/memory"));
        self.peak_io_stall_pct = self.peak_io_stall_pct.max(pressure("/proc/pressure/io"));
        self.peak_resident_mb = self.peak_resident_mb.max(resident_mb(std::process::id()));
    }
}

fn meminfo() -> Option<String> {
    std::fs::read_to_string("/proc/meminfo").ok()
}

impl Machine {
    /// This machine now, or none where nothing tells its memory.
    pub(super) fn now() -> Option<Self> {
        if cfg!(target_os = "macos") {
            return Some(Self {
                total_mb: said_by("sysctl", &["-n", "hw.memsize"])?
                    .trim()
                    .parse::<u64>()
                    .ok()?
                    / (1024 * 1024),
                available_mb: available_on_a_mac(&said_by("vm_stat", &[])?)?,
                cores: cores(),
            });
        }
        let info = meminfo()?;
        Some(Self {
            total_mb: memory_mb(&info, "MemTotal:")?,
            available_mb: memory_mb(&info, "MemAvailable:")?,
            cores: cores(),
        })
    }
}

/// What `program` prints, or none when it fails.
fn said_by(program: &str, args: &[&str]) -> Option<String> {
    let output = std::process::Command::new(program)
        .args(args)
        .output()
        .ok()?;
    output
        .status
        .success()
        .then(|| String::from_utf8(output.stdout).ok())?
}

/// The megabytes a new process can get, by the pages `vm_stat` counts: the free ones, and those macOS gives
/// away first.
fn available_on_a_mac(vm_stat: &str) -> Option<u64> {
    let (_, size) = vm_stat.lines().next()?.split_once("page size of ")?;
    let size: u64 = size.split_once(' ')?.0.parse().ok()?;
    let pages = |key: &str| {
        let count = vm_stat.lines().find_map(|line| line.strip_prefix(key))?;
        count.trim().trim_end_matches('.').parse::<u64>().ok()
    };
    let available =
        pages("Pages free:")? + pages("Pages inactive:")? + pages("Pages speculative:")?;
    Some(available * size / (1024 * 1024))
}

pub(super) fn cores() -> u64 {
    thread::available_parallelism().map_or(4, |cores| cores.get() as u64)
}

/// Samples a turn on a thread of its own until it is stopped, and tells the others what the run holds.
pub(super) struct Sampler {
    stop: Sender<()>,
    thread: JoinHandle<(Memory, Option<Used>)>,
}

impl Sampler {
    /// Measures this process and what it runs in `worktree`.
    pub(super) fn start(running: Running, worktree: PathBuf) -> Self {
        let (stop, stopped) = mpsc::channel();
        let thread = thread::spawn(move || {
            let mut memory = Memory::default();
            let mut own = Own::new(std::process::id(), worktree);
            let began = Instant::now();
            loop {
                memory.sample();
                own.sample();
                running.holds(own.holds_mb);
                if stopped.recv_timeout(SAMPLE) != Err(RecvTimeoutError::Timeout) {
                    return (memory, own.used(began.elapsed()));
                }
            }
        });
        Self { stop, thread }
    }

    /// What it sampled, or none when its thread failed.
    pub(super) fn stop(self) -> Option<(Memory, Option<Used>)> {
        drop(self.stop);
        self.thread.join().ok()
    }
}

/// What one run takes: its own processes and the Gradle daemon that builds in its worktree. The daemon left
/// the process tree of whoever started it and serves every worktree, but it works in the folder of the build
/// it runs, and never on two builds at once.
struct Own {
    root: u32,
    worktree: PathBuf,
    /// The processor time of each tree when it was last read, by its root. A process that ends hands its
    /// time to its parent, so only the sum over a tree never goes back.
    ticks: HashMap<u32, u64>,
    worked: u64,
    holds_mb: u64,
    peak_mb: u64,
    peak_daemon_mb: u64,
}

impl Own {
    fn new(root: u32, worktree: PathBuf) -> Self {
        Self {
            root,
            worktree,
            ticks: HashMap::new(),
            worked: 0,
            holds_mb: 0,
            peak_mb: 0,
            peak_daemon_mb: 0,
        }
    }

    fn sample(&mut self) {
        let Some(processes) = processes() else {
            return;
        };
        let daemons = processes
            .iter()
            .filter(|(id, it)| {
                it.java
                    && daemon_works_in(**id)
                        .is_some_and(|folder| folder.starts_with(&self.worktree))
            })
            .map(|(id, _)| *id);
        let (mut pages, mut daemon_pages) = (0, 0);
        let mut seen = HashSet::new();
        for root in std::iter::once(self.root).chain(daemons) {
            let tree = below(root, &processes);
            let ticks = tree.iter().map(|id| processes[id].ticks).sum();
            // What a daemon did before this run is not its work.
            let before = self.ticks.insert(root, ticks).unwrap_or(ticks);
            self.worked += u64::saturating_sub(ticks, before);
            let held: u64 = tree
                .into_iter()
                .filter(|id| seen.insert(*id))
                .filter_map(own_pages)
                .sum();
            pages += held;
            if root != self.root {
                daemon_pages += held;
            }
        }
        self.peak_daemon_mb = self.peak_daemon_mb.max(megabytes(daemon_pages));
        self.holds_mb = megabytes(pages);
        self.peak_mb = self.peak_mb.max(self.holds_mb);
    }

    fn used(&self, time: Duration) -> Option<Used> {
        let seconds = self.worked as f64 / constant(libc::_SC_CLK_TCK) as f64;
        (self.peak_mb > 0).then(|| Used {
            memory_mb: self.peak_mb,
            daemon_mb: self.peak_daemon_mb,
            cores: (seconds / time.as_secs_f64().max(1.0)).round() as u64,
        })
    }
}

fn constant(name: libc::c_int) -> u64 {
    // SAFETY: sysconf only reads a constant of the system.
    u64::try_from(unsafe { libc::sysconf(name) })
        .unwrap_or(1)
        .max(1)
}

fn megabytes(pages: u64) -> u64 {
    pages * constant(libc::_SC_PAGESIZE) / (1024 * 1024)
}

/// Where process `id` works, when that is a Gradle daemon: the folder of its build, or Gradle's own while it
/// has none.
fn daemon_works_in(id: u32) -> Option<PathBuf> {
    let command = std::fs::read(format!("/proc/{id}/cmdline")).ok()?;
    if !String::from_utf8_lossy(&command).contains("GradleDaemon") {
        return None;
    }
    std::fs::read_link(format!("/proc/{id}/cwd")).ok()
}

/// Gradle keeps what its daemons write in `<its home>/daemon/<version>`, and they wait for work there.
fn is_waiting_room(folder: &Path) -> bool {
    folder
        .parent()
        .is_some_and(|parent| parent.ends_with("daemon"))
}

pub(super) fn is_idle_daemon(id: u32) -> bool {
    daemon_works_in(id).is_some_and(|folder| is_waiting_room(&folder))
}

/// The Gradle daemons of this machine that build nothing.
pub(super) fn idle_daemons() -> Vec<Idle> {
    // Without `/proc` nobody measures memory, so nobody waits for theirs either.
    let Some(processes) = processes() else {
        return Vec::new();
    };
    processes
        .iter()
        .filter(|(id, it)| it.java && is_idle_daemon(**id))
        .map(|(id, _)| {
            let tree = below(*id, &processes);
            Idle {
                id: *id,
                holds_mb: megabytes(tree.iter().filter_map(|id| own_pages(*id)).sum()),
                processes: tree,
            }
        })
        .collect()
}

/// Asks process `id` to end.
pub(super) fn end(id: u32) {
    if let Ok(id) = libc::pid_t::try_from(id) {
        // SAFETY: kill only sends a signal.
        unsafe { libc::kill(id, libc::SIGTERM) };
    }
}

/// The memory pages only process `id` has. Those of files it reads count as available to the machine.
fn own_pages(id: u32) -> Option<u64> {
    let text = std::fs::read_to_string(format!("/proc/{id}/statm")).ok()?;
    let mut pages = text.split_whitespace().skip(1).map(str::parse::<u64>);
    let (resident, shared) = (pages.next()?.ok()?, pages.next()?.ok()?);
    Some(resident.saturating_sub(shared))
}

/// Percentage of the last ten seconds when all non-idle tasks stalled.
fn pressure(path: &str) -> Option<u64> {
    let text = std::fs::read_to_string(path).ok()?;
    let value = text
        .lines()
        .find_map(|line| line.strip_prefix("full avg10="))?;
    value.split_once('.')?.0.parse().ok()
}

fn memory_mb(text: &str, key: &str) -> Option<u64> {
    let rest = text.lines().find_map(|line| line.strip_prefix(key))?;
    Some(rest.trim().strip_suffix(" kB")?.parse::<u64>().ok()? / 1024)
}

struct Process {
    parent: u32,
    java: bool,
    resident_pages: u64,
    /// The processor time of it and of its children that ended.
    ticks: u64,
}

/// Every process of the machine. None where `/proc` is missing.
fn processes() -> Option<HashMap<u32, Process>> {
    let entries = std::fs::read_dir("/proc").ok()?.flatten();
    Some(
        entries
            .filter_map(|entry| {
                let id = entry.file_name().to_str()?.parse().ok()?;
                // It can end after the folder was read.
                let stat = std::fs::read_to_string(entry.path().join("stat")).ok()?;
                Some((id, Process::parse(&stat)?))
            })
            .collect(),
    )
}

impl Process {
    /// From a `/proc/<pid>/stat`, whose second field is a command name that may hold spaces and
    /// parentheses.
    fn parse(stat: &str) -> Option<Self> {
        let (name, rest) = stat.rsplit_once(')')?;
        let fields: Vec<&str> = rest.split_whitespace().collect();
        let number = |at: usize| fields.get(at)?.parse::<u64>().ok();
        Some(Self {
            parent: u32::try_from(number(1)?).ok()?,
            java: name.ends_with("(java"),
            resident_pages: number(21)?,
            ticks: number(11)? + number(12)? + number(13)? + number(14)?,
        })
    }
}

/// `root` and every process below it.
fn below(root: u32, processes: &HashMap<u32, Process>) -> Vec<u32> {
    let mut children: HashMap<u32, Vec<u32>> = HashMap::new();
    for (id, process) in processes {
        children.entry(process.parent).or_default().push(*id);
    }
    let mut tree: Vec<u32> = processes
        .contains_key(&root)
        .then_some(root)
        .into_iter()
        .collect();
    let mut at = 0;
    while let Some(id) = tree.get(at) {
        tree.extend(children.remove(id).into_iter().flatten());
        at += 1;
    }
    tree
}

/// What `root` and every process below it have resident.
fn resident_mb(root: u32) -> Option<u64> {
    let processes = processes()?;
    let tree = below(root, &processes);
    let pages: u64 = tree.iter().map(|id| processes[id].resident_pages).sum();
    Some(pages * constant(libc::_SC_PAGESIZE) / (1024 * 1024))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gradle_s_cache_hits_sum_over_the_builds_of_a_log() {
        let log = "BUILD SUCCESSFUL in 3s\n\
                   12 actionable tasks: 3 executed, 4 from cache, 5 up-to-date\n\
                   1 actionable task: 1 executed\n";
        assert_eq!(
            GradleTasks::of(log),
            Some(GradleTasks {
                executed: 4,
                from_cache: 4,
                up_to_date: 5
            })
        );
        assert_eq!(GradleTasks::of("Compiling xtask\n"), None);
    }

    #[test]
    fn a_mac_has_its_free_and_inactive_pages_available() {
        let vm_stat = "Mach Virtual Memory Statistics: (page size of 16384 bytes)\n\
                       Pages free:                                    13214.\n\
                       Pages active:                                1586569.\n\
                       Pages inactive:                              1584478.\n\
                       Pages speculative:                              1190.\n\
                       Pages wired down:                             402310.\n";
        assert_eq!(available_on_a_mac(vm_stat), Some(24_982));
        assert_eq!(available_on_a_mac("Pages free: 13214.\n"), None);
    }

    /// Without this a queue starts everything that waits at once.
    #[test]
    fn this_machine_tells_its_memory() {
        let machine = Machine::now().unwrap();
        assert!(machine.available_mb > 0 && machine.available_mb < machine.total_mb);
    }

    /// Measures only a tree of its own, since every other test shares this process.
    #[test]
    #[cfg(target_os = "linux")]
    fn the_memory_of_every_process_below_the_root_counts() {
        let holds_60_mb = "x=$(head -c 60000000 /dev/zero | tr '\\0' a); echo; read _";
        let mut root = std::process::Command::new("sh")
            .args(["-c", "sh -c \"$1\"; exit", "sh", holds_60_mb])
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::piped())
            .spawn()
            .unwrap();
        // The inner shell prints once it holds the text.
        std::io::Read::read_exact(root.stdout.as_mut().unwrap(), &mut [0]).unwrap();
        let below = resident_mb(root.id()).unwrap();
        drop(root.stdin.take());
        root.wait().unwrap();
        assert!((57..200).contains(&below), "{below} MB");
    }

    /// Something else keeps this machine busy meanwhile: every other test, and this one.
    #[test]
    #[cfg(target_os = "linux")]
    fn a_run_is_charged_for_its_own_work_and_not_for_what_runs_beside_it() {
        let spin = |seconds: &str| {
            std::process::Command::new("timeout")
                .args([seconds, "sh", "-c", "while :; do :; done"])
                .spawn()
                .unwrap()
        };
        let mut beside: Vec<_> = (0..3).map(|_| spin("4")).collect();
        let (mut idle, mut works) = (
            std::process::Command::new("sleep")
                .arg("4")
                .spawn()
                .unwrap(),
            spin("4"),
        );
        let mut runs = [idle.id(), works.id()].map(|id| Own::new(id, PathBuf::from("/nowhere")));
        let began = Instant::now();
        for _ in 0..4 {
            runs.iter_mut().for_each(Own::sample);
            thread::sleep(Duration::from_millis(700));
        }
        runs.iter_mut().for_each(Own::sample);
        let worked = runs
            .each_ref()
            .map(|it| it.worked as f64 / constant(libc::_SC_CLK_TCK) as f64);
        let time = began.elapsed().as_secs_f64();
        for child in beside.iter_mut().chain([&mut idle, &mut works]) {
            child.kill().unwrap();
            child.wait().unwrap();
        }
        assert!(worked[0] < 0.1, "the idle one did {worked:?} s");
        assert!(
            worked[1] > 0.1 && worked[1] < time * 1.3,
            "{worked:?} s in {time} s"
        );
    }

    fn turn(name: &str, passed: bool, seconds: u64, memory_mb: u64, cores: u64) -> Turn {
        Turn {
            name: name.to_owned(),
            run_id: None,
            worktree: PathBuf::new(),
            queued_at_secs: 0,
            queued_millis: 0,
            held_millis: seconds * 1000,
            passed: Some(passed),
            parts: BTreeMap::new(),
            gradle: None,
            cargo_compiles: None,
            memory: None,
            used: Some(Used {
                memory_mb,
                daemon_mb: 0,
                cores,
            }),
        }
    }

    #[test]
    fn a_question_nobody_asked_before_needs_what_the_last_questions_took() {
        let dir = tempfile::tempdir().unwrap();
        let history = dir.path().join("heavy.jsonl");
        let add = |turn: Turn| turn.append(&history).unwrap();
        add(turn("generate", true, 60, 9000, 9));
        add(turn("try 1", true, 60, 1000, 1));
        add(turn("try 2", true, 20, 2000, 1));
        assert_eq!(need(&history, "try new"), None, "two say too little");

        add(turn("try 3", true, 300, 5000, 2));
        let new = need(&history, "try new").unwrap();
        assert_eq!((new.memory_mb, new.cores), (3000, 1));
        assert_eq!(new.millis, None, "how long it takes stays unknown");
        assert_eq!(
            need(&history, "build"),
            None,
            "only a question is like the others"
        );
        assert_eq!(
            need(&history, "try 3").unwrap().memory_mb,
            5000 + 2048,
            "its own turns count first"
        );
    }

    #[test]
    fn a_run_needs_the_memory_it_takes_at_most_and_the_cores_it_usually_keeps_busy() {
        let dir = tempfile::tempdir().unwrap();
        let history = dir.path().join("heavy.jsonl");
        let add = |turn: Turn| turn.append(&history).unwrap();
        add(turn("other", true, 1, 9000, 9));
        assert_eq!(need(&history, "it"), None);

        add(turn("it", true, 60, 1000, 4));
        let once = need(&history, "it").unwrap();
        assert_eq!(
            (once.memory_mb, once.cores),
            (1500, 4),
            "one turn is enough to know it"
        );

        assert_eq!(need(&history, "other").unwrap().memory_mb, 9000 + 2048);

        // One slow night on every core does not reserve them all from then on.
        add(turn("it", true, 90, 1000, 16));
        add(turn("it", true, 70, 1000, 3));
        add(turn("it", false, 5, 2000, 1));
        add(turn("it", true, 65, 8000, 4));
        let often = need(&history, "it").unwrap();
        assert_eq!(
            (often.memory_mb, often.peak_mb, often.cores),
            (2300, 8000, 4),
            "what the machine keeps free covers one turn far above the others"
        );
        for _ in 0..8 {
            add(turn("cached", true, 5, 300, 4));
        }
        add(turn("cached", true, 65, 9900, 4));
        assert_eq!(
            need(&history, "cached").unwrap().memory_mb,
            9900 - 6 * 1024,
            "it does not cover all of this one"
        );
        assert_eq!(
            often.millis,
            Some((60_000, 90_000)),
            "one that failed stopped early"
        );
    }
}

/// Cargo can still hit sccache for these invocations. This measures rebuild requests.
pub(super) fn cargo_compiles(log: &str) -> usize {
    log.lines()
        .filter(|line| line.trim_start().starts_with("Compiling "))
        .count()
}

#[cfg(test)]
mod cache_tests {
    use super::*;
    #[test]
    fn counts_cargo_compilations_without_recording_package_names() {
        assert_eq!(
            cargo_compiles("   Compiling private v1\n   Checking other\n   Compiling second v1\n"),
            2
        );
    }
}
