//! What a turn under the heavy lock cost: how long it queued, how long it ran and how much memory
//! it took. Every turn adds one line of JSON to a history that outlives the worktree.

use std::collections::{BTreeMap, HashMap};
use std::fs::OpenOptions;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::thread::{self, JoinHandle};
use std::time::Duration;

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize};

/// How often memory is read; a shorter peak can be missed.
const SAMPLE: Duration = Duration::from_secs(1);

/// One turn under the heavy lock.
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
        if let Ok(info) = std::fs::read_to_string("/proc/meminfo") {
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

/// Samples [`Memory`] on a thread of its own until it is stopped.
pub(super) struct Sampler {
    stop: Sender<()>,
    thread: JoinHandle<Memory>,
}

impl Sampler {
    pub(super) fn start() -> Self {
        let (stop, stopped) = mpsc::channel();
        let thread = thread::spawn(move || {
            let mut memory = Memory::default();
            loop {
                memory.sample();
                if stopped.recv_timeout(SAMPLE) != Err(RecvTimeoutError::Timeout) {
                    return memory;
                }
            }
        });
        Self { stop, thread }
    }

    /// What it sampled, or none when its thread failed.
    pub(super) fn stop(self) -> Option<Memory> {
        drop(self.stop);
        self.thread.join().ok()
    }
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
