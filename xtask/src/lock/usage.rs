//! What a turn in a heavy turn cost: how long it queued, how long it ran and how much memory
//! it took. Every turn adds one line of JSON to a history that outlives the worktree.

use std::collections::{BTreeMap, HashMap};
use std::fs::OpenOptions;
use std::io::{BufRead as _, BufReader, Write as _};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::thread::{self, JoinHandle};
use std::time::Duration;

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize};

use super::admission::{Machine, Need};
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
    /// What the turn took of the machine, daemons outside its process group included. None when it ran
    /// beside another, since nobody can tell their shares apart.
    #[serde(default)]
    pub took: Option<Took>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Took {
    pub memory_mb: u64,
    pub cores: u64,
}

/// How many measured turns say what the next one needs.
const TURNS: usize = 10;
/// With fewer, a run still gets the machine for itself.
const LEAST_TURNS: usize = 3;
/// The room above the largest turn, in percent.
const MARGIN: u64 = 15;

/// What a run called `name` needs, by its last measured turns in `history`.
pub(super) fn need(history: &Path, name: &str) -> Option<Need> {
    let file = std::fs::File::open(history).ok()?;
    let mut turns: Vec<(Took, u64)> = BufReader::new(file)
        .lines()
        .map_while(Result::ok)
        // Written by an xtask that measured something else.
        .filter_map(|line| serde_json::from_str::<Turn>(&line).ok())
        .filter(|turn| turn.name == name)
        // One that failed may have stopped early.
        .filter(|turn| turn.passed != Some(false))
        .filter_map(|turn| Some((turn.took?, turn.held_millis)))
        .collect();
    let last = turns.split_off(turns.len().saturating_sub(TURNS));
    if last.len() < LEAST_TURNS {
        return None;
    }
    let memory_mb = last.iter().map(|(took, _)| took.memory_mb).max()?;
    Some(Need {
        memory_mb: memory_mb * (100 + MARGIN) / 100,
        cores: last.iter().map(|(took, _)| took.cores).max()?.max(1),
        millis: Some((
            last.iter().map(|(_, millis)| *millis).min()?,
            last.iter().map(|(_, millis)| *millis).max()?,
        )),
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
    /// This machine now, or none where `/proc` is missing.
    pub(super) fn now() -> Option<Self> {
        let info = meminfo()?;
        Some(Self {
            total_mb: memory_mb(&info, "MemTotal:")?,
            available_mb: memory_mb(&info, "MemAvailable:")?,
            cores: cores(),
        })
    }
}

pub(super) fn cores() -> u64 {
    thread::available_parallelism().map_or(4, |cores| cores.get() as u64)
}

/// The time every core was busy and the time that passed on all of them, in ticks since the start.
fn ticks() -> Option<(u64, u64)> {
    let stat = std::fs::read_to_string("/proc/stat").ok()?;
    let ticks: Vec<u64> = stat
        .lines()
        .next()?
        .split_whitespace()
        .skip(1)
        // The guests' time is part of the user's already.
        .take(8)
        .filter_map(|ticks| ticks.parse().ok())
        .collect();
    let idle = ticks.get(3)? + ticks.get(4)?;
    let all: u64 = ticks.iter().sum();
    Some((all - idle, all))
}

/// Samples a turn on a thread of its own until it is stopped, and tells the others what the run holds.
pub(super) struct Sampler {
    stop: Sender<()>,
    thread: JoinHandle<(Memory, Option<Took>)>,
}

impl Sampler {
    pub(super) fn start(running: Running) -> Self {
        let (stop, stopped) = mpsc::channel();
        let thread = thread::spawn(move || {
            let mut memory = Memory::default();
            let mut alone = true;
            let began = (Machine::now(), ticks());
            loop {
                memory.sample();
                running.holds(resident_mb(std::process::id()).unwrap_or(0));
                alone &= running.is_alone();
                if stopped.recv_timeout(SAMPLE) != Err(RecvTimeoutError::Timeout) {
                    return (memory, alone.then(|| took(&memory, began)).flatten());
                }
            }
        });
        Self { stop, thread }
    }

    /// What it sampled, or none when its thread failed.
    pub(super) fn stop(self) -> Option<(Memory, Option<Took>)> {
        drop(self.stop);
        self.thread.join().ok()
    }
}

fn took(memory: &Memory, (machine, before): (Option<Machine>, Option<(u64, u64)>)) -> Option<Took> {
    let ((busy, all), (busy_before, all_before)) = (ticks()?, before?);
    let machine = machine?;
    let used = machine
        .available_mb
        .saturating_sub(memory.lowest_available_mb?);
    let ticks = (all - all_before).max(1);
    Some(Took {
        memory_mb: used.max(memory.peak_resident_mb?),
        cores: ((busy - busy_before) * machine.cores).div_ceil(ticks),
    })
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

/// What `root` and every process below it have resident.
fn resident_mb(root: u32) -> Option<u64> {
    let mut children: HashMap<u32, Vec<u32>> = HashMap::new();
    let mut pages: HashMap<u32, u64> = HashMap::new();
    for entry in std::fs::read_dir("/proc").ok()?.flatten() {
        let Some(process) = entry.file_name().to_str().and_then(|it| it.parse().ok()) else {
            continue;
        };
        // It ended since the folder was read.
        let Ok(stat) = std::fs::read_to_string(entry.path().join("stat")) else {
            continue;
        };
        let Some((parent, resident)) = parent_and_pages(&stat) else {
            continue;
        };
        children.entry(parent).or_default().push(process);
        pages.insert(process, resident);
    }
    let mut below = vec![root];
    let mut total = 0;
    while let Some(process) = below.pop() {
        if let Some(resident) = pages.get(&process) {
            total += resident;
        }
        if let Some(children) = children.remove(&process) {
            below.extend(children);
        }
    }
    // SAFETY: sysconf only reads a constant of the system.
    let page = u64::try_from(unsafe { libc::sysconf(libc::_SC_PAGESIZE) }).ok()?;
    Some(total * page / (1024 * 1024))
}

/// The parent and the resident pages in a `/proc/<pid>/stat`, whose second field is a command name
/// that may hold spaces and parentheses.
fn parent_and_pages(stat: &str) -> Option<(u32, u64)> {
    let mut after_name = stat.rsplit_once(')')?.1.split_whitespace();
    let parent = after_name.nth(1)?.parse().ok()?;
    let pages = after_name.nth(19)?.parse().ok()?;
    Some((parent, pages))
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
