//! Event clock in milliseconds. A waiting ticket never sees future durations.
use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashMap, VecDeque};

use super::Turn;

#[derive(Clone, Copy, PartialEq, Debug)]
pub(super) enum Policy {
    Fifo,
    Short,
    Affinity,
    Pair,
    PairShort,
}

#[derive(Default)]
pub(super) struct Estimates(HashMap<String, VecDeque<u64>>);

impl Estimates {
    pub(super) fn learn(&mut self, job: &Turn) {
        if job.name == "heavy" || job.passed != Some(true) {
            return;
        }
        let samples = self.0.entry(job.name.clone()).or_default();
        samples.push_back(job.held_millis);
        if samples.len() > 32 {
            samples.pop_front();
        }
    }

    pub(super) fn short(&self, name: &str) -> Option<u64> {
        let samples = self.0.get(name)?;
        if samples.len() < 5 || samples.iter().any(|&v| v > 60_000) {
            return None;
        }
        let mut values: Vec<_> = samples.iter().copied().collect();
        values.sort_unstable();
        Some(values[(values.len() * 3).div_ceil(4) - 1])
    }
}

/// A hypothesis only. Never used to authorize actual concurrent builds.
pub(super) fn pair(a: &Turn, b: &Turn) -> bool {
    let candidate = |name: &str| {
        matches!(
            name,
            "services" | "backend:lint" | "backend:test" | "panel:app" | "panel:analyze"
        )
    };
    a.worktree != b.worktree
        && (a.name == "services" || b.name == "services")
        && candidate(&a.name)
        && candidate(&b.name)
}

pub(super) struct ResultTimes {
    pub arrival: Vec<u64>,
    pub finish: Vec<u64>,
    pub pairs: usize,
}

pub(super) fn arrival(t: &Turn) -> u64 {
    t.queued_at_secs * 1000
}

struct Ticket {
    index: usize,
    // Rank the whole run, but only the step dispatched now can delay an older
    // ticket. Later steps rejoin the queue and pay for their own overtakes.
    estimate: Option<u64>,
    step: Option<u64>,
}

#[derive(Default)]
struct Budget {
    skips: usize,
    charged: u64,
}

fn choose(
    queue: &[Ticket],
    policy: Policy,
    jobs: &[Turn],
    previous: Option<usize>,
    budgets: &[Budget],
    owners: &[usize],
) -> usize {
    if !matches!(policy, Policy::Short | Policy::PairShort | Policy::Affinity) {
        return 0;
    }
    let mut best = None;
    for (pos, ticket) in queue.iter().enumerate().skip(1) {
        let (Some(cost), Some(step)) = (ticket.estimate, ticket.step) else {
            continue;
        };
        if policy == Policy::Affinity
            && previous.is_none_or(|last| jobs[last].worktree != jobs[ticket.index].worktree)
        {
            continue;
        }
        if queue[..pos].iter().all(|other| {
            let budget = &budgets[owners[other.index]];
            budget.skips < 2
                && budget.charged + step <= 120_000
                && other.estimate.is_none_or(|older| older >= 2 * cost)
        }) && best.is_none_or(|(_, old)| cost < old)
        {
            best = Some((pos, cost));
        }
    }
    best.map_or(0, |(pos, _)| pos)
}

pub(super) fn replay(jobs: &[Turn], policy: Policy, linked: bool) -> ResultTimes {
    let n = jobs.len();
    let mut times = ResultTimes {
        arrival: vec![0; n],
        finish: vec![0; n],
        pairs: 0,
    };
    let mut pending = BinaryHeap::new();
    let mut follow = vec![None; n];
    let mut last_tree = HashMap::new();
    let mut last_run = HashMap::new();
    let mut first = HashMap::new();
    let mut owners = Vec::new();
    let mut runs = vec![Vec::new(); n];
    for (i, job) in jobs.iter().enumerate() {
        let owner = job
            .run_id
            .as_ref()
            .map_or(i, |id| *first.entry(id).or_insert(i));
        owners.push(owner);
        runs[owner].push(i);
        let predecessor = if linked {
            last_tree.insert(&job.worktree, i)
        } else {
            last_run.insert(owner, i)
        };
        if let Some(last) = predecessor {
            let prior = &jobs[last];
            let gap = arrival(job)
                .saturating_sub(arrival(prior) + prior.queued_millis + prior.held_millis);
            follow[last] = Some((i, gap));
        } else {
            pending.push(Reverse((arrival(job), i)));
        }
    }
    let slots = if matches!(policy, Policy::Pair | Policy::PairShort) {
        2
    } else {
        1
    };
    let mut history = Estimates::default();
    let mut budgets: Vec<_> = (0..n).map(|_| Budget::default()).collect();
    let mut queue = Vec::new();
    let mut active: Vec<usize> = Vec::new();
    let mut charges: Vec<Vec<(usize, u64)>> = vec![vec![]; n];
    let mut started = vec![0; n];
    let mut previous = None;
    let mut now = 0;
    loop {
        active.retain(|&i| {
            if times.finish[i] > now {
                return true;
            }
            previous = Some(i);
            history.learn(&jobs[i]);
            for &(owner, reserved) in &charges[i] {
                budgets[owner].charged += (times.finish[i] - started[i]).saturating_sub(reserved);
            }
            if let Some((j, gap)) = follow[i] {
                pending.push(Reverse((now + gap, j)));
            }
            false
        });
        while let Some(&Reverse((at, i))) = pending.peek() {
            if at > now {
                break;
            }
            pending.pop();
            times.arrival[i] = at;
            let estimate = runs[owners[i]]
                .iter()
                .filter(|&&j| j >= i)
                .try_fold(0_u64, |sum, &j| Some(sum + history.short(&jobs[j].name)?))
                .filter(|&cost| cost <= 60_000);
            queue.push(Ticket {
                index: i,
                estimate,
                step: history.short(&jobs[i].name),
            });
        }
        let stagger = active.first().map_or(0, |&i| started[i] + 30_000);
        if !queue.is_empty() && active.len() < slots && now >= stagger {
            let pos = choose(&queue, policy, jobs, previous, &budgets, &owners);
            let i = queue[pos].index;
            if active.iter().all(|&j| pair(&jobs[i], &jobs[j])) {
                for skipped in &queue[..pos] {
                    let owner = owners[skipped.index];
                    budgets[owner].skips += 1;
                    if let Some(reserved) = queue[pos].step {
                        budgets[owner].charged += reserved;
                        charges[i].push((owner, reserved));
                    }
                }
                queue.remove(pos);
                started[i] = now;
                times.finish[i] = now + jobs[i].held_millis;
                if let Some(&j) = active.first() {
                    // Both do 1/1.3 units of work per millisecond while overlapping.
                    let extra = jobs[i].held_millis.min(times.finish[j] - now) * 3 / 10;
                    times.finish[i] += extra;
                    times.finish[j] += extra;
                    times.pairs += 1;
                }
                active.push(i);
                continue;
            }
        }
        let next = active
            .iter()
            .map(|&i| times.finish[i])
            .chain(pending.peek().map(|r| r.0.0))
            .chain((slots == 2 && active.len() == 1 && stagger > now).then_some(stagger))
            .min();
        let Some(next) = next else { break };
        now = next;
    }
    times
}
