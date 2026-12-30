//! Which waiting run may start now. A pure function over the line, what runs and what the machine has
//! left, so every waiter comes to the same answer.
//!
//! Runs start in the order they came. One further back may pass the first only when that costs the first
//! nothing: when both fit beside each other, or when it is over before the first could have started.

use serde::{Deserialize, Serialize};

/// The memory no run may count on, for the desktop, the editors and the agents.
pub const KEPT_FREE_MB: u64 = 6 * 1024;

/// The part of the machine's memory a run gets that nobody measured yet, in percent. With it a desktop
/// still fits beside [`KEPT_FREE_MB`].
const WHOLE_PERCENT: u64 = 55;

/// What a run takes, from its earlier turns.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Need {
    pub memory_mb: u64,
    pub cores: u64,
    /// The shortest and the longest it took, or none when nobody knows.
    pub millis: Option<(u64, u64)>,
}

impl Need {
    /// The whole machine: what a run needs until enough turns measured it.
    pub fn whole(machine: &Machine) -> Self {
        Self {
            memory_mb: machine.total_mb * WHOLE_PERCENT / 100,
            cores: machine.cores,
            millis: None,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Machine {
    pub total_mb: u64,
    /// What is available now, with the runs that already started.
    pub available_mb: u64,
    pub cores: u64,
}

/// A run that started.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Started {
    pub need: Need,
    /// What it holds now, which `available_mb` no longer has.
    pub holds_mb: u64,
    pub since_millis: u64,
}

impl Started {
    /// What it may still take.
    fn grows_mb(&self) -> u64 {
        self.need.memory_mb.saturating_sub(self.holds_mb)
    }

    /// The soonest it can be over, in milliseconds from now.
    fn ends_after(&self) -> u64 {
        self.need.millis.map_or(0, |(shortest, _)| {
            shortest.saturating_sub(self.since_millis)
        })
    }
}

/// The place in `line` of the run that may start now, if any. A waiter that did not say what it needs,
/// `None`, comes from before this and runs only alone, so nobody passes it.
pub fn next(line: &[Option<Need>], running: &[Started], machine: &Machine) -> Option<usize> {
    let front = (*line.first()?)?;
    if fits(front, running, machine) {
        return Some(0);
    }
    let soonest = soonest_start(front, running, machine);
    line.iter().enumerate().skip(1).find_map(|(at, need)| {
        let need = (*need)?;
        let costs_nothing = need.millis.is_some_and(|(_, longest)| longest <= soonest)
            // The rest of the machine is large enough for both once what runs now is over.
            || fits_together(front, need, running, machine);
        (fits(need, running, machine) && costs_nothing).then_some(at)
    })
}

/// An unmeasured run starts on an idle machine that has as much again as is kept free: nobody can say
/// what it needs, and it is measured from then on.
fn fits(need: Need, running: &[Started], machine: &Machine) -> bool {
    if running.is_empty() && need.millis.is_none() {
        return machine.available_mb >= 2 * KEPT_FREE_MB;
    }
    let spoken_for: u64 = running.iter().map(Started::grows_mb).sum();
    let busy: u64 = running.iter().map(|it| it.need.cores).sum();
    machine.available_mb >= KEPT_FREE_MB + spoken_for + need.memory_mb
        && busy + need.cores <= machine.cores
}

/// Whether `front` fits beside `other` when nothing else runs any more.
fn fits_together(front: Need, other: Need, running: &[Started], machine: &Machine) -> bool {
    let freed: u64 = running.iter().map(|it| it.holds_mb).sum();
    machine.available_mb + freed >= KEPT_FREE_MB + front.memory_mb + other.memory_mb
        && front.cores + other.cores <= machine.cores
}

/// The soonest `front` can start, in milliseconds from now, as the runs before it end. 0 when nobody can
/// tell, so nothing passes it on a guess.
fn soonest_start(front: Need, running: &[Started], machine: &Machine) -> u64 {
    let mut left: Vec<Started> = running.to_vec();
    let mut machine = *machine;
    left.sort_by_key(|it| std::cmp::Reverse(it.ends_after()));
    while let Some(over) = left.pop() {
        machine.available_mb += over.holds_mb;
        if fits(front, &left, &machine) {
            return over.ends_after();
        }
    }
    0
}

#[cfg(test)]
mod tests {
    use proptest::prelude::*;

    use super::*;

    const GB: u64 = 1024;

    fn machine(available_gb: u64) -> Machine {
        Machine {
            total_mb: 32 * GB,
            available_mb: available_gb * GB,
            cores: 16,
        }
    }

    fn need(gb: u64, cores: u64, minutes: Option<(u64, u64)>) -> Need {
        Need {
            memory_mb: gb * GB,
            cores,
            millis: minutes.map(|(a, b)| (a * 60_000, b * 60_000)),
        }
    }

    fn started(need: Need, holds_gb: u64, minutes: u64) -> Started {
        Started {
            need,
            holds_mb: holds_gb * GB,
            since_millis: minutes * 60_000,
        }
    }

    #[test]
    fn two_runs_start_together_only_when_both_leave_enough_free() {
        let small = need(4, 4, Some((1, 2)));
        let line = [Some(small)];
        assert_eq!(next(&line, &[], &machine(10)), Some(0));
        assert_eq!(next(&line, &[], &machine(9)), None);
        // One that started and will take 8 GB more leaves 10 of the 18 available.
        let growing = started(need(9, 4, None), 1, 0);
        assert_eq!(next(&line, &[growing], &machine(18)), Some(0));
        assert_eq!(next(&line, &[growing], &machine(17)), None);
        // Memory alone is not enough.
        let busy = started(need(1, 13, None), 1, 0);
        assert_eq!(next(&line, &[busy], &machine(24)), None);
    }

    #[test]
    fn an_unmeasured_run_gets_the_machine_for_itself() {
        let whole = Need::whole(&machine(24));
        assert_eq!(next(&[Some(whole)], &[], &machine(12)), Some(0));
        assert_eq!(next(&[Some(whole)], &[], &machine(11)), None);
        let small = started(need(1, 1, Some((1, 1))), 1, 0);
        assert_eq!(next(&[Some(whole)], &[small], &machine(24)), None);
    }

    #[test]
    fn a_small_run_passes_only_when_the_first_loses_nothing() {
        let first = need(16, 16, None);
        let runs = started(need(8, 8, Some((10, 20))), 8, 4);
        // The first can start in 6 minutes at the soonest.
        let passes = |longest| {
            let small = need(2, 2, Some((1, longest)));
            next(&[Some(first), Some(small)], &[runs], &machine(16))
        };
        assert_eq!(passes(6), Some(1));
        assert_eq!(passes(7), None);
        // Nobody knows how long this one takes.
        let unknown = need(2, 2, None);
        assert_eq!(
            next(&[Some(first), Some(unknown)], &[runs], &machine(16)),
            None
        );
    }

    #[test]
    fn a_run_from_before_this_is_never_passed() {
        let small = need(1, 1, Some((0, 0)));
        assert_eq!(next(&[None, Some(small)], &[], &machine(24)), None);
    }

    fn any_need() -> impl Strategy<Value = Need> {
        (
            1_u64..20,
            1_u64..=16,
            prop::option::of((0_u64..20, 0_u64..20)),
        )
            .prop_map(|(gb, cores, minutes)| {
                need(gb, cores, minutes.map(|(a, b)| (a.min(b), a.max(b))))
            })
    }

    proptest! {
        #![proptest_config(ProptestConfig {
            cases: 500,
            rng_seed: proptest::test_runner::RngSeed::Fixed(20_261_230),
            failure_persistence: None,
            ..ProptestConfig::default()
        })]

        /// Every run stays within what its earlier turns took. Runs start whenever they may, and end at
        /// any moment their earlier turns allow.
        #[test]
        fn no_start_takes_the_kept_memory_or_moves_the_first_back(
            line in prop::collection::vec(any_need(), 1..6),
            running in prop::collection::vec((any_need(), 0_u64..20), 0..4),
        ) {
            let running: Vec<Started> = running
                .into_iter()
                .map(|(need, minutes)| Started { need, holds_mb: need.memory_mb / 2, since_millis: minutes * 60_000 })
                .collect();
            let held: u64 = running.iter().map(|it| it.holds_mb).sum();
            let machine = Machine { total_mb: 32 * GB, available_mb: (26 * GB).saturating_sub(held), cores: 16 };
            let waiting: Vec<Option<Need>> = line.iter().copied().map(Some).collect();
            let Some(at) = next(&waiting, &running, &machine) else { return Ok(()) };
            let chosen = line[at];
            if running.is_empty() && chosen.millis.is_none() {
                return Ok(());
            }
            let grown: u64 = running.iter().map(Started::grows_mb).sum();
            prop_assert!(machine.available_mb >= grown + chosen.memory_mb + KEPT_FREE_MB);
            if at > 0 {
                let before = soonest_start(line[0], &running, &machine);
                let mut with = running.clone();
                with.push(Started {
                    // It takes as long as it can and holds what it needs from the start.
                    need: Need { millis: chosen.millis.map(|(_, longest)| (longest, longest)), ..chosen },
                    holds_mb: chosen.memory_mb,
                    since_millis: 0,
                });
                let after = Machine { available_mb: machine.available_mb - chosen.memory_mb, ..machine };
                let moved = soonest_start(line[0], &with, &after);
                prop_assert!(moved <= before || fits_together(line[0], chosen, &running, &machine));
            }
        }
    }
}
