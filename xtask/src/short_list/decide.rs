//! The rules of the short list as a pure function: the same facts, the same previous list and the same
//! day always give the same list.
//!
//! Core units come first, then the units that earned a place, then breadth fills what is left of the
//! budget. Ties go to the smaller name. Two things keep the list from moving with every night's noise:
//! a unit on the list keeps its price until the measured one is far off, and a newcomer takes a place
//! only when it is clearly better.

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet};

use jiff::ToSpan as _;
use jiff::civil::Date;

use super::file::{Place, Rule};
use super::lines::LineSet;
use super::rules::{Limits, TestRules};
use super::{Part, TestId};
use crate::night::incident::{Cause, Incident};

/// What a unit costs at least: its class or file loads before its first test starts.
const LEAST_MILLIS: u64 = 100;

/// What the nights measured of one unit.
#[derive(Clone, Debug, Default)]
pub struct Unit {
    /// The milliseconds each of its tests takes in its short form.
    pub tests: BTreeMap<String, u64>,
    pub lines: LineSet,
}

impl Unit {
    fn millis(&self) -> u64 {
        self.tests.values().sum::<u64>().max(LEAST_MILLIS)
    }

    fn slowest(&self) -> u64 {
        self.tests.values().copied().max().unwrap_or(0)
    }
}

/// The next list of one part, and what a person has to decide because the rules cannot.
#[derive(Debug, PartialEq, Eq)]
pub struct Decision {
    pub places: Vec<Place>,
    pub complaints: Vec<String>,
}

pub fn decide(
    part: Part,
    rules: &TestRules,
    units: &BTreeMap<String, Unit>,
    previous: &[Place],
    incidents: &[Incident],
    today: Date,
) -> Decision {
    let mut list = Draft {
        limits: &rules.limits,
        units,
        previous: previous
            .iter()
            .map(|place| (place.unit.as_str(), place))
            .collect(),
        today,
        places: BTreeMap::new(),
        complaints: Vec::new(),
    };
    list.core(rules, part);
    list.earned(part, incidents);
    list.breadth();
    Decision {
        places: list.places.into_values().collect(),
        complaints: list.complaints,
    }
}

/// The tests that fail now and then and are not repaired yet. A core test never is among them: its
/// promise is not proven while it is unreliable, so it keeps blocking.
pub fn unreliable<'a>(rules: &TestRules, incidents: &'a [Incident]) -> BTreeMap<&'a TestId, Date> {
    let mut held = BTreeMap::new();
    for incident in incidents
        .iter()
        .filter(|it| it.cause == Cause::Sometimes && it.fixed.is_none())
    {
        let core = incident
            .section
            .short_list()
            .map(|part| rules.core_tests(part))
            .unwrap_or_default();
        for seen in &incident.sightings {
            if !core.contains(&seen.test) {
                held.entry(&seen.test).or_insert(incident.found);
            }
        }
    }
    held
}

struct Draft<'a> {
    limits: &'a Limits,
    units: &'a BTreeMap<String, Unit>,
    previous: BTreeMap<&'a str, &'a Place>,
    today: Date,
    places: BTreeMap<&'a str, Place>,
    complaints: Vec<String>,
}

impl<'a> Draft<'a> {
    fn core(&mut self, rules: &'a TestRules, part: Part) {
        for promise in rules.promises(part) {
            for test in &promise.tests {
                let measured = self
                    .units
                    .get_key_value(&test.unit)
                    .and_then(|(id, unit)| Some((id, *unit.tests.get(&test.name)?)));
                let Some((unit, millis)) = measured else {
                    self.complaints.push(format!(
                        "nothing ran for the core promise {:?}: there is no test {test}",
                        promise.promise
                    ));
                    continue;
                };
                if millis > seconds(self.limits.core_test_seconds) {
                    self.complaints.push(format!(
                        "{test} takes {:.1} s, more than the {} s a core test may take",
                        millis as f64 / 1000.0,
                        self.limits.core_test_seconds
                    ));
                }
                self.place(unit, Rule::Core, promise.promise.clone(), None);
            }
        }
        let used = self.used();
        if used > seconds(self.limits.core_seconds) {
            self.complaints.push(format!(
                "the core tests of {part} take {:.0} s, more than their {} s",
                used as f64 / 1000.0,
                self.limits.core_seconds
            ));
        }
    }

    /// One place for each break the list missed: the cheapest unit that saw it.
    fn earned(&mut self, part: Part, incidents: &'a [Incident]) {
        let mut found: BTreeMap<&str, &Incident> = BTreeMap::new();
        for incident in incidents {
            let ends = incident
                .found
                .saturating_add(i64::from(self.limits.earned_days).days());
            if incident.section.short_list() == Some(part) && self.today < ends {
                let first = found.entry(incident.origin()).or_insert(incident);
                if (incident.found, &incident.id) < (first.found, &first.id) {
                    *first = incident;
                }
            }
        }
        // By unit, with the latest break it saw.
        let mut seats: BTreeMap<&str, &Incident> = BTreeMap::new();
        for incident in found.into_values() {
            let mut proven: Vec<&str> = incident
                .proven()
                .into_iter()
                .filter_map(|seen| Some(self.units.get_key_value(&seen.test.unit)?.0.as_str()))
                .collect();
            if proven.iter().any(|unit| self.places.contains_key(unit)) {
                continue;
            }
            proven.retain(|unit| self.is_quick(unit));
            let Some(unit) = proven
                .into_iter()
                .min_by_key(|unit| (self.price(unit), *unit))
            else {
                continue;
            };
            let latest = seats.entry(unit).or_insert(incident);
            if (incident.found, &incident.id) > (latest.found, &latest.id) {
                *latest = incident;
            }
        }
        let room = seconds(self.limits.earned_seconds).min(self.room());
        let mut seats: Vec<_> = seats
            .into_iter()
            .filter(|(unit, _)| self.price(unit) <= room)
            .collect();
        seats.sort_by_key(|(unit, incident)| (incident.found, *unit));
        let mut total: u64 = seats.iter().map(|(unit, _)| self.price(unit)).sum();
        for (unit, incident) in seats {
            if total > room {
                total -= self.price(unit);
                continue;
            }
            let what = match (&incident.merge, incident.cause) {
                (Some(merge), Cause::Fix) => format!("proves the fix in {merge}"),
                (Some(merge), _) => format!("saw what {merge} broke"),
                (None, _) => format!("saw incident {}", incident.id),
            };
            self.place(unit, Rule::Earned, what, Some(incident.found));
        }
    }

    /// Again and again the unit that adds the most lines for its time.
    fn breadth(&mut self) {
        let mut covered = LineSet::default();
        for unit in self.places.keys() {
            covered.add(&self.units[*unit].lines);
        }
        let mut candidates: Vec<Candidate> = self
            .units
            .iter()
            .filter(|(id, _)| !self.places.contains_key(id.as_str()) && self.is_quick(id))
            .map(|(id, unit)| Candidate {
                id,
                price: self.price(id),
                incumbent: self.previous.contains_key(id.as_str()),
                adds: unit.lines.beyond(&covered),
                counted: 0,
            })
            .collect();
        let better = u64::from(100 + self.limits.better_by_percent);
        // The first list takes whatever fits. Later a newcomer also needs some room to spare, or a unit
        // that just did not fit would get in with a slightly quicker night.
        let settled = !self.previous.is_empty();
        let mut room = self.room();
        let mut round = 0;
        loop {
            candidates.retain(|it| {
                let needs = if settled && !it.incumbent {
                    it.price * better / 100
                } else {
                    it.price
                };
                it.adds >= self.limits.least_new_lines && needs <= room
            });
            let Some(best) = candidates.iter_mut().max_by(|a, b| a.compare(b, better)) else {
                return;
            };
            // What a unit adds only shrinks as others join, so an old count is an upper bound and only
            // the leader needs a new one.
            if best.counted < round {
                best.adds = self.units[best.id].lines.beyond(&covered);
                best.counted = round;
                continue;
            }
            let (id, adds) = (best.id, best.adds);
            covered.add(&self.units[id].lines);
            room -= best.price;
            round += 1;
            candidates.retain(|it| it.id != id);
            self.place(
                id,
                Rule::Breadth,
                format!("ran {adds} lines no other unit here ran"),
                None,
            );
        }
    }

    /// A unit that holds its place for the same rule keeps its reason and its date, so the file only
    /// changes where the list does.
    fn place(&mut self, unit: &'a str, rule: Rule, why: String, since: Option<Date>) {
        if self.places.contains_key(unit) {
            return;
        }
        let before = self
            .previous
            .get(unit)
            .filter(|place| place.rule == rule && rule == Rule::Breadth);
        let place = Place {
            unit: unit.to_owned(),
            millis: self.price(unit),
            rule,
            why: before.map_or(why, |place| place.why.clone()),
            since: since.unwrap_or_else(|| {
                self.previous
                    .get(unit)
                    .filter(|place| place.rule == rule)
                    .map_or(self.today, |place| place.since)
            }),
        };
        self.places.insert(unit, place);
    }

    /// What the unit costs: what the list says, unless the nights now measure something clearly else.
    fn price(&self, unit: &str) -> u64 {
        let measured = self.units[unit].millis();
        let far = u64::from(100 + self.limits.better_by_percent);
        match self.previous.get(unit) {
            Some(place)
                if measured * 100 <= place.millis * far && place.millis * 100 <= measured * far =>
            {
                place.millis
            }
            _ => measured,
        }
    }

    /// Whether every test of the unit is quick enough for a place nobody chose. A unit on the list may
    /// be a little over, so it does not come and go with a slow night.
    fn is_quick(&self, unit: &str) -> bool {
        let mut limit = seconds(self.limits.automatic_test_seconds);
        if self.previous.contains_key(unit) {
            limit = limit * u64::from(100 + self.limits.better_by_percent) / 100;
        }
        self.units[unit].slowest() <= limit
    }

    fn used(&self) -> u64 {
        self.places.values().map(|place| place.millis).sum()
    }

    fn room(&self) -> u64 {
        seconds(self.limits.budget_seconds).saturating_sub(self.used())
    }
}

struct Candidate<'a> {
    id: &'a str,
    price: u64,
    incumbent: bool,
    /// The lines it adds to the list as it was in the round `counted`.
    adds: usize,
    counted: u32,
}

impl Candidate<'_> {
    /// By lines for its time, where a unit on the list counts `better` percent of its own.
    fn compare(&self, other: &Self, better: u64) -> Ordering {
        let worth = |it: &Self, per: u64| {
            let weight = if it.incumbent { better } else { 100 };
            it.adds as u128 * u128::from(weight) * u128::from(per)
        };
        worth(self, other.price)
            .cmp(&worth(other, self.price))
            .then(self.incumbent.cmp(&other.incumbent))
            .then(other.id.cmp(self.id))
    }
}

fn seconds(seconds: u32) -> u64 {
    u64::from(seconds) * 1000
}

/// The units of `places`, for a caller that only runs them.
pub fn units(places: &[Place]) -> BTreeSet<&str> {
    places.iter().map(|place| place.unit.as_str()).collect()
}

#[cfg(test)]
mod tests;
