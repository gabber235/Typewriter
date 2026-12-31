//! Which waiting run may start now. A pure function over the line, what runs and what the machine has
//! left, so every waiter comes to the same answer.
//!
//! Runs start in the order they came. One further back may pass the first only when that costs the first
//! nothing: when both fit beside each other, or when it is over before the first could have started. Many
//! that each cost nothing still can together. So once the first waited for [`PATIENCE`], everyone who
//! passes it leaves it the room to start beside them, and it only waits for the runs from before.

use std::time::Duration;

use serde::{Deserialize, Serialize};

/// The memory no run may count on, for the desktop, the editors and the agents.
pub const KEPT_FREE_MB: u64 = 6 * 1024;

/// The most a run nobody measured yet is taken for. Most take far less. One that takes more eats into
/// [`KEPT_FREE_MB`] and holds back whoever comes next, since every start looks at what is really left.
const ASSUMED_MB: u64 = 8 * 1024;

/// A run that keeps no more than this part of the cores busy hardly slows another down.
const LIGHT: u64 = 4;

/// How long runs may pass the first because they fit beside it. From then on they leave it the room to
/// start beside them.
const PATIENCE: Duration = Duration::from_secs(5 * 60);

/// What stays free when the first waited longer than that and starts beside others. Less than
/// [`KEPT_FREE_MB`], or a large run waits until nothing else runs here at all.
const LEAST_FREE_MB: u64 = 2 * 1024;

/// What a run takes, from its earlier turns. Memory is a promise, since a machine without any stops. Cores
/// are what it usually keeps busy: with too few of them, work only takes longer.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Need {
    pub memory_mb: u64,
    /// How much of that a Gradle daemon holds, which may be there already.
    #[serde(default)]
    pub daemon_mb: u64,
    pub cores: u64,
    /// The shortest and the longest it took, or none when nobody knows.
    pub millis: Option<(u64, u64)>,
}

impl Need {
    /// What a run is taken for until it was measured once.
    pub fn assumed(machine: &Machine) -> Self {
        Self {
            memory_mb: ASSUMED_MB.min(machine.total_mb / 4),
            daemon_mb: 0,
            cores: machine.cores / LIGHT,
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

    /// Whether it passed a first that has `waited` this long after that one lost its patience.
    fn came_after_patience(&self, waited: Duration) -> bool {
        waited
            .checked_sub(PATIENCE)
            .is_some_and(|past| u128::from(self.since_millis) <= past.as_millis())
    }

    /// The soonest it can be over, in milliseconds from now.
    fn ends_after(&self) -> u64 {
        self.need.millis.map_or(0, |(shortest, _)| {
            shortest.saturating_sub(self.since_millis)
        })
    }
}

/// The place in `line` of the run that may start now, if any. A waiter that did not say what it needs,
/// `None`, comes from before this and runs only alone, so nobody passes it. The first has `waited` this long.
pub fn next(
    line: &[Option<Need>],
    waited: Duration,
    running: &[Started],
    machine: &Machine,
) -> Option<usize> {
    let front = (*line.first()?)?;
    let patient = waited < PATIENCE;
    if fits(front, running, machine) || !patient && fits_tightly(front, running, machine) {
        return Some(0);
    }
    let soonest = soonest_start(front, running, machine);
    line.iter().enumerate().skip(1).find_map(|(at, need)| {
        let need = (*need)?;
        let costs_nothing = need.millis.is_some_and(|(_, longest)| longest <= soonest)
            // The rest of the machine is large enough for both once what runs now is over.
            || patient && fits_together(front, need, running, machine)
            || !patient && leaves_room(front, need, waited, running, machine);
        (fits(need, running, machine) && costs_nothing).then_some(at)
    })
}

/// On a machine that runs nothing else, a run also starts with less room than it may take: waiting would
/// not give it more.
fn fits(need: Need, running: &[Started], machine: &Machine) -> bool {
    let spoken_for: u64 = running.iter().map(Started::grows_mb).sum();
    let busy: u64 = running.iter().map(|it| it.need.cores).sum();
    let room = machine.available_mb >= KEPT_FREE_MB + spoken_for + need.memory_mb;
    let alone = running.is_empty();
    (room || alone && machine.available_mb >= 2 * KEPT_FREE_MB)
        && (alone || cores_for(need.cores, busy, machine))
}

/// Whether `need` has room beside `running` when each takes all it may, with less left over than usual.
fn fits_tightly(need: Need, running: &[Started], machine: &Machine) -> bool {
    let spoken_for: u64 = running.iter().map(Started::grows_mb).sum();
    let busy: u64 = running.iter().map(|it| it.need.cores).sum();
    machine.available_mb >= LEAST_FREE_MB + spoken_for + need.memory_mb
        && cores_for(need.cores, busy, machine)
}

/// Whether `front` can still start beside `other`, and beside everyone else who passed it after it lost its
/// patience, once the runs from before are over.
fn leaves_room(
    front: Need,
    other: Need,
    waited: Duration,
    running: &[Started],
    machine: &Machine,
) -> bool {
    let (mut beside, before): (Vec<Started>, Vec<Started>) = running
        .iter()
        .partition(|it| it.came_after_patience(waited));
    beside.push(Started {
        need: other,
        holds_mb: 0,
        since_millis: 0,
    });
    let freed: u64 = before.iter().map(|it| it.holds_mb).sum();
    let after = Machine {
        available_mb: machine.available_mb + freed,
        ..*machine
    };
    fits_tightly(front, &beside, &after)
}

/// Whether a run that keeps `wants` cores busy may join `busy` ones. Work waits on disks and on itself, so
/// half again as many as there are still get along, and a light one may always join until there are twice
/// as many.
fn cores_for(wants: u64, busy: u64, machine: &Machine) -> bool {
    let all = busy + wants;
    2 * all <= 3 * machine.cores || wants * LIGHT <= machine.cores && all <= 2 * machine.cores
}

/// Whether `front` fits beside `other` when nothing else runs any more.
fn fits_together(front: Need, other: Need, running: &[Started], machine: &Machine) -> bool {
    let freed: u64 = running.iter().map(|it| it.holds_mb).sum();
    machine.available_mb + freed >= KEPT_FREE_MB + front.memory_mb + other.memory_mb
        && cores_for(front.cores, other.cores, machine)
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

    /// The first only just came.
    fn next(line: &[Option<Need>], running: &[Started], machine: &Machine) -> Option<usize> {
        super::next(line, Duration::ZERO, running, machine)
    }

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
            daemon_mb: 0,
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
    }

    #[test]
    fn cores_hold_back_only_a_heavy_run_beside_heavy_ones() {
        let busy = [started(need(1, 16, None), 1, 0)];
        let joins = |cores, running: &[Started]| {
            next(&[Some(need(1, cores, None))], running, &machine(24)) == Some(0)
        };
        assert!(joins(4, &busy), "a light one joins a machine that is full");
        assert!(joins(8, &busy));
        assert!(!joins(9, &busy));
        assert!(!joins(4, &[busy[0], started(need(1, 13, None), 1, 0)]));
        assert!(joins(99, &[]), "alone, it may take them all");
    }

    #[test]
    fn a_run_nobody_measured_shares_the_machine_and_a_third_waits_for_memory() {
        let unknown = Need::assumed(&machine(24));
        assert_eq!(next(&[Some(unknown)], &[], &machine(12)), Some(0));
        assert_eq!(next(&[Some(unknown)], &[], &machine(11)), None);
        let heavy = started(need(9, 9, Some((3, 9))), 2, 0);
        assert_eq!(next(&[Some(unknown)], &[heavy], &machine(24)), Some(0));
        let small = started(unknown, 0, 0);
        assert_eq!(next(&[Some(unknown)], &[small], &machine(28)), Some(0));
        assert_eq!(next(&[Some(unknown)], &[small, small], &machine(28)), None);
        // One that took more than anybody thought leaves less for the next.
        let grown = started(unknown, 14, 1);
        assert_eq!(next(&[Some(unknown)], &[grown], &machine(13)), None);
    }

    #[test]
    fn a_run_larger_than_the_machine_still_starts_alone() {
        let huge = need(30, 16, Some((1, 2)));
        assert_eq!(next(&[Some(huge)], &[], &machine(28)), Some(0));
        let small = started(need(1, 1, Some((1, 1))), 1, 0);
        assert_eq!(next(&[Some(huge)], &[small], &machine(27)), None);
    }

    #[test]
    fn a_small_run_passes_only_when_the_first_loses_nothing() {
        let first = need(17, 16, None);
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
    fn small_runs_keep_passing_until_the_first_could_no_longer_start_beside_them() {
        let first = need(14, 12, None);
        let small = need(2, 1, None);
        let large = started(need(8, 8, Some((10, 20))), 8, 9);
        let waited = PATIENCE * 2;
        let line = [Some(first), Some(small)];
        let with = |passed: usize, large: Option<Started>, available| {
            let running: Vec<_> = large
                .into_iter()
                .chain(std::iter::repeat_n(started(small, 2, 1), passed))
                .collect();
            super::next(&line, waited, &running, &machine(available))
        };
        assert_eq!(with(0, Some(large), 12), Some(1));
        assert_eq!(with(1, Some(large), 10), Some(1));
        assert_eq!(
            with(2, Some(large), 8),
            None,
            "a third takes the first its room"
        );
        assert_eq!(
            with(2, None, 16),
            Some(0),
            "it does not wait for the small ones"
        );
    }

    #[test]
    fn the_first_never_starts_beside_others_without_the_memory_all_of_them_may_take() {
        let first = [Some(need(12, 4, None))];
        let growing = [started(need(4, 1, None), 1, 0)];
        let starts = |available| super::next(&first, PATIENCE, &growing, &machine(available));
        assert_eq!(starts(17), Some(0));
        assert_eq!(starts(16), None);
        assert_eq!(
            next(&first, &growing, &machine(17)),
            None,
            "it only just came"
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
            if running.is_empty() && at == 0 {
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

        /// However many runs pass, the first starts once those from before it lost its patience are over.
        #[test]
        fn whoever_passes_a_first_that_waited_long_leaves_it_room(
            line in prop::collection::vec(any_need(), 2..6),
            running in prop::collection::vec((any_need(), 0_u64..20), 1..4),
            waited in 5_u64..20,
        ) {
            let running: Vec<Started> = running
                .into_iter()
                .map(|(need, minutes)| Started { need, holds_mb: need.memory_mb / 2, since_millis: minutes * 60_000 })
                .collect();
            let held: u64 = running.iter().map(|it| it.holds_mb).sum();
            let machine = Machine { total_mb: 32 * GB, available_mb: (26 * GB).saturating_sub(held), cores: 16 };
            let waiting: Vec<Option<Need>> = line.iter().copied().map(Some).collect();
            let waited = Duration::from_secs(waited * 60);
            let Some(at) = super::next(&waiting, waited, &running, &machine) else { return Ok(()) };
            let grown: u64 = running.iter().map(Started::grows_mb).sum();
            prop_assert!(machine.available_mb >= grown + line[at].memory_mb + LEAST_FREE_MB);
            let over_in_time = line[at].millis.is_some_and(|(_, longest)| {
                longest <= soonest_start(line[0], &running, &machine)
            });
            if at == 0 || over_in_time {
                return Ok(());
            }
            let (mut beside, before): (Vec<Started>, Vec<Started>) =
                running.iter().partition(|it| it.came_after_patience(waited));
            beside.push(Started { need: line[at], holds_mb: 0, since_millis: 0 });
            let freed: u64 = before.iter().map(|it| it.holds_mb).sum();
            let after = Machine { available_mb: machine.available_mb + freed, ..machine };
            prop_assert_eq!(super::next(&waiting[..1], waited, &beside, &after), Some(0));
        }
    }
}
