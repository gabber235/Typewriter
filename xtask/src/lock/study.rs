//! Re-evaluate the last two weeks after each local check. Only the live FIFO
//! grants locks. The experiment has no authority to run or skip commands.
mod replay;
#[cfg(test)]
mod tests;

use std::collections::{HashMap, HashSet};
use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, Seek, SeekFrom, Write};
use std::path::Path;
use std::sync::LazyLock;
use std::time::{SystemTime, UNIX_EPOCH};

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize, de::DeserializeOwned};

use super::{HEAVY_LOCK, history, now_secs, usage::Turn};
#[cfg(test)]
use replay::{Estimates, pair};
use replay::{Policy, ResultTimes, arrival, replay};

pub fn run_id() -> &'static str {
    static ID: LazyLock<String> = LazyLock::new(|| {
        format!(
            "{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_else(|e| e.duration())
                .as_nanos()
        )
    });
    &ID
}

#[derive(Serialize, Deserialize)]
pub struct Check {
    pub id: String,
    pub elapsed_ms: u64,
    pub heavy_ms: u64,
    pub light_ms: u64,
    pub passed: bool,
    pub steps: Vec<String>,
}

impl Check {
    // Generation is on both paths. Only after it finishes can light work overlap
    // the remaining heavy steps. Preserve time outside the simulated turns.
    fn project(&self, observed: u64, projected: u64, generation: (u64, u64)) -> u64 {
        let (before, after) = generation;
        let overhead = self
            .elapsed_ms
            .saturating_sub(self.heavy_ms.max(before + self.light_ms));
        let heavy = self.heavy_ms.saturating_sub(observed) + projected;
        overhead + heavy.max(after + self.light_ms)
    }

    pub fn record(&self) -> Result<()> {
        if std::env::var_os("CI").is_some() {
            return Ok(());
        }
        let Some(path) = history(Path::new(HEAVY_LOCK)) else {
            return Ok(());
        };
        let folder = path.parent().context("missing state directory")?;
        fs::create_dir_all(folder)?;
        let line = format!("{}\n", serde_json::to_string(self)?);
        OpenOptions::new()
            .append(true)
            .create(true)
            .open(folder.join("checks.jsonl"))?
            .write_all(line.as_bytes())?;
        if self.steps.is_empty() {
            return Ok(());
        }
        // Avoid overlapping analyses. Never wait for another writer or hold a build lock.
        let writer = OpenOptions::new()
            .create(true)
            .append(true)
            .open(folder.join("queue.lock"))?;
        if writer.try_lock().is_err() {
            return Ok(());
        }
        let text = analyze(&path)?;
        let tmp = folder.join("queue.tmp");
        fs::write(&tmp, text)?;
        fs::rename(tmp, folder.join("queue.txt"))?;
        Ok(())
    }
}

pub fn report() -> Result<()> {
    let path = history(Path::new(HEAVY_LOCK)).context("no local state directory")?;
    println!("{}", analyze(&path)?);
    Ok(())
}

// The log is shared with older worktrees. A partial final record may still be in flight.
fn recent<T: DeserializeOwned>(path: &Path) -> Result<Vec<T>> {
    let mut file = match File::open(path) {
        Ok(f) => f,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(vec![]),
        Err(e) => return Err(e.into()),
    };
    let offset = file.metadata()?.len().saturating_sub(8 * 1024 * 1024);
    file.seek(SeekFrom::Start(offset))?;
    let mut rows = std::collections::VecDeque::new();
    for line in BufReader::new(file).lines() {
        if let Ok(row) = serde_json::from_str(&line?) {
            if rows.len() == 4096 {
                rows.pop_front();
            }
            rows.push_back(row);
        }
    }
    Ok(rows.into())
}

fn analyze(path: &Path) -> Result<String> {
    let mut jobs: Vec<Turn> = recent(path)?;
    let now = now_secs();
    jobs.retain(|job| {
        (now.saturating_sub(14 * 86400)..=now).contains(&job.queued_at_secs)
            && job.held_millis < 7 * 86_400_000
            && job.queued_millis < 7 * 86_400_000
    });
    jobs.sort_by_key(arrival);
    let checks: Vec<Check> = recent(&path.with_file_name("checks.jsonl"))?;
    Ok(compare(&jobs, &checks))
}

fn percentile(values: &[u64], p: usize) -> u64 {
    let mut sorted = values.to_vec();
    sorted.sort_unstable();
    sorted[(sorted.len() * p).div_ceil(100) - 1]
}

struct Sample<'a> {
    check: &'a Check,
    indices: Vec<usize>,
}

fn samples<'a>(jobs: &[Turn], checks: &'a [Check]) -> Vec<Sample<'a>> {
    let mut groups: HashMap<&str, Vec<usize>> = HashMap::new();
    for (i, job) in jobs.iter().enumerate() {
        if let Some(id) = job.run_id.as_deref() {
            groups.entry(id).or_default().push(i);
        }
    }
    checks
        .iter()
        .filter_map(|check| {
            let indices = groups.remove(check.id.as_str())?;
            indices
                .iter()
                .map(|&i| &jobs[i].name)
                .eq(&check.steps)
                .then_some(Sample { check, indices })
        })
        .collect()
}

fn feedback(jobs: &[Turn], runs: &[Sample<'_>], times: &ResultTimes) -> Vec<u64> {
    if runs.is_empty() {
        return times
            .finish
            .iter()
            .zip(&times.arrival)
            .map(|(f, a)| f - a)
            .collect();
    }
    runs.iter()
        .map(|sample| {
            let mut observed = 0;
            let mut projected = 0;
            let mut generation = (0, 0);
            for &i in &sample.indices {
                let before = jobs[i].held_millis + jobs[i].queued_millis;
                let after = times.finish[i] - times.arrival[i];
                if jobs[i].name == "generate" {
                    generation = (before, after);
                }
                observed += before;
                projected += after;
            }
            sample.check.project(observed, projected, generation)
        })
        .collect()
}

fn compare(jobs: &[Turn], checks: &[Check]) -> String {
    if jobs.is_empty() {
        return "No completed heavy turns in the last 14 days.".into();
    }
    let runs = samples(jobs, checks);
    let days = runs
        .iter()
        .map(|r| jobs[r.indices[0]].queued_at_secs / 86400)
        .collect::<HashSet<_>>()
        .len();
    let failures = runs.iter().filter(|r| !r.check.passed).count();
    let mut text = format!(
        "Shadow only · live FIFO · up to 14 days / 4096 turns\n{} turns, {} complete heavy checks ({failures} failed), {days} check days\n",
        jobs.len(),
        runs.len()
    );
    text.push_str(&resources(jobs));
    if runs.is_empty() {
        text.push_str("Step estimates only until complete checks arrive.\n");
    }
    text.push_str("Milliseconds to completion. Pair models a 30s stagger and 30% overlap cost.\n");
    let policies = [
        Policy::Short,
        Policy::Affinity,
        Policy::Pair,
        Policy::PairShort,
    ];
    let mut scores = [0; 4];
    let mut eligible = [true; 4];
    for linked in [false, true] {
        let baseline = feedback(jobs, &runs, &replay(jobs, Policy::Fifo, linked));
        let median = percentile(&baseline, 50);
        let tail = percentile(&baseline, 95);
        text.push_str(&format!(
            "{} arrivals · FIFO median {median}, p95 {tail}\n",
            if linked { "Worktree-linked" } else { "Fixed" }
        ));
        for (i, policy) in policies.iter().enumerate() {
            let times = replay(jobs, *policy, linked);
            let values = feedback(jobs, &runs, &times);
            let middle = percentile(&values, 50);
            let p95 = percentile(&values, 95);
            let harm = values
                .iter()
                .zip(&baseline)
                .map(|(a, b)| a.saturating_sub(*b))
                .fold(0, u64::max);
            let rejected = p95 > tail || harm > 120_000 || middle > median;
            eligible[i] &= !rejected && middle * 100 <= median * 95 && median > 0;
            scores[i] += middle;
            text.push_str(&format!(
                "  {policy:?} median {middle}, p95 {p95}, worst extra {harm}, {} pairs · {}\n",
                times.pairs,
                if rejected { "rejected" } else { "observing" }
            ));
        }
    }
    let winner = (0..4)
        .filter(|&i| eligible[i] && runs.len() >= 30 && days >= 3)
        .min_by_key(|&i| scores[i]);
    if let Some(i) = winner {
        text.push_str(&format!(
            "Candidate for controlled validation: {:?}. No live change.",
            policies[i]
        ));
    } else {
        text.push_str("Keep FIFO. Require 30 checks over 3 days, 5% median gain in both models, no p95 loss and at most 120s extra per check.");
    }
    text
}

fn resources(jobs: &[Turn]) -> String {
    let mut hits = [0_u64; 2];
    let mut tasks = [0_u64; 2];
    let mut compiles = [0_usize; 2];
    let mut builds = [0_usize; 2];
    let mut pressure = None;
    let mut swap = None;
    let mut io = None;
    let mut previous = None;
    let mut low = None;
    for job in jobs {
        if let Some(mb) = job.memory.as_ref().and_then(|m| m.lowest_available_mb) {
            low = Some(low.map_or(mb, |v: u64| v.min(mb)));
        }
        if let Some(memory) = &job.memory {
            pressure = pressure.max(memory.peak_memory_stall_pct);
            io = io.max(memory.peak_io_stall_pct);
            swap = swap.max(memory.peak_swap_mb);
        }
        if let Some(count) = job.cargo_compiles
            && let Some(last) = previous
        {
            let switch = usize::from(last != &job.worktree);
            compiles[switch] += count;
            builds[switch] += 1;
        }
        if let Some(g) = &job.gradle
            && let Some(last) = previous
        {
            let switch = usize::from(last != &job.worktree);
            hits[switch] += g.from_cache;
            tasks[switch] += g.from_cache + g.executed + g.up_to_date;
        }
        previous = Some(&job.worktree);
    }
    let show = |v: Option<u64>| v.map_or_else(|| "unknown".into(), |v| v.to_string());
    format!(
        "Host: min available {} MiB, peak swap {} MiB, peak full stalls (10s) memory {}%, I/O {}%.\nGradle cache hits/tasks after same tree {}/{}, switch {}/{}.\nCargo compile requests/builds after same tree {}/{}, switch {}/{}.\n",
        show(low),
        show(swap),
        show(pressure),
        show(io),
        hits[0],
        tasks[0],
        hits[1],
        tasks[1],
        compiles[0],
        builds[0],
        compiles[1],
        builds[1]
    )
}
