use std::cell::RefCell;
use std::collections::BTreeMap;

use jiff::civil::date;

use super::*;
use crate::measured::Broken;
use crate::night::history::{TestFacts, UnitFacts};

const TONIGHT: Date = date(2026, 12, 30);

fn merge(commit: &str, title: &str) -> Merge {
    Merge {
        commit: commit.to_owned(),
        number: None,
        title: title.to_owned(),
    }
}

/// A trunk of commits `m0`, `m1` and so on, where each test breaks at one of them or fails in some of
/// its runs from one on.
#[derive(Default)]
struct Trunk {
    titles: Vec<&'static str>,
    /// From which commit a unit fails, in how many of each 20 runs.
    broken: BTreeMap<&'static str, (usize, u32)>,
    edited: BTreeSet<String>,
    listed: BTreeSet<String>,
    asked: RefCell<Vec<String>>,
    /// The commit whose code does not build.
    broken_build: Option<usize>,
}

impl Trunk {
    fn at(commit: &str) -> usize {
        commit[1..].parse().unwrap()
    }

    fn fails(&self, unit: &str, commit: &str, times: u32) -> u32 {
        match self.broken.get(unit) {
            Some((from, of_20)) if Self::at(commit) >= *from => (of_20 * times).div_ceil(20),
            _ => 0,
        }
    }

    fn judge(&self, sections: &Sections, earlier: &[Earlier], incidents: &mut Vec<Incident>) {
        let night = Night {
            date: TONIGHT,
            sections,
            earlier,
        };
        judge(&night, incidents, &mut { self }, self).unwrap();
    }
}

impl Lab for &Trunk {
    fn failures(
        &mut self,
        _: Section,
        test: &TestId,
        commit: &str,
        times: u32,
    ) -> Result<Option<u32>> {
        self.asked.borrow_mut().push(format!("{commit} x{times}"));
        if self.broken_build == Some(Trunk::at(commit)) {
            anyhow::bail!("{commit} does not build");
        }
        // Once out of 20 is not seen when it runs twice more.
        Ok(Some(match self.broken.get(test.unit.as_str()) {
            Some((_, of_20)) if *of_20 < 10 && times < 20 => 0,
            _ => self.fails(&test.unit, commit, times),
        }))
    }

    fn ever_fails(
        &mut self,
        section: Section,
        test: &TestId,
        commit: &str,
        times: u32,
    ) -> Result<bool> {
        Ok(self
            .failures(section, test, commit, times)?
            .is_some_and(|failed| failed > 0))
    }

    fn failures_before_fix(&mut self, _: Section, test: &TestId, merge: &Merge) -> Result<u32> {
        let before = format!("m{}", Trunk::at(&merge.commit) - 1);
        Ok(self.fails(&test.unit, &before, 1))
    }
}

impl Repository for Trunk {
    fn merges(&self, good: &str, bad: &str) -> Result<Vec<Merge>> {
        Ok((Self::at(good) + 1..=Self::at(bad))
            .map(|n| merge(&format!("m{n}"), self.titles.get(n).unwrap_or(&"feat: it")))
            .collect())
    }

    fn edited(&self, _: &str, _: &str) -> Result<BTreeSet<String>> {
        Ok(self.edited.clone())
    }

    fn listed(&self, _: &str) -> Result<BTreeSet<String>> {
        Ok(self.listed.clone())
    }
}

/// A Kotlin night at `commit` in which each of `units` passed or failed.
fn night(commit: &str, units: &[(&str, bool)]) -> Sections {
    let units = units
        .iter()
        .map(|(unit, passed)| {
            let facts = TestFacts {
                millis: 10,
                failure: (!passed).then(|| Broken {
                    message: "expected 1".to_owned(),
                    own_check: true,
                }),
            };
            let tests = BTreeMap::from([("t".to_owned(), facts)]);
            ((*unit).to_owned(), UnitFacts { tests })
        })
        .collect();
    Sections::from([(
        Section::Kotlin,
        Facts {
            commit: commit.to_owned(),
            seed: None,
            trouble: None,
            cluster: None,
            units,
        },
    )])
}

fn earlier(commit: &str, units: &[(&str, bool)]) -> Earlier {
    Earlier {
        sections: night(commit, units),
    }
}

#[test]
fn a_mistake_is_traced_to_its_merge_by_halving() {
    let trunk = Trunk {
        broken: BTreeMap::from([("a", (6, 20)), ("b", (6, 20)), ("c", (3, 20))]),
        listed: BTreeSet::from(["b".to_owned()]),
        ..Trunk::default()
    };
    let mut incidents = Vec::new();
    trunk.judge(
        &night("m16", &[("a", false), ("b", false), ("c", false)]),
        &[earlier("m0", &[("a", true), ("b", true), ("c", true)])],
        &mut incidents,
    );
    let told: Vec<_> = incidents
        .iter()
        .map(|it| {
            (
                it.id.as_str(),
                it.cause,
                it.merge.as_ref().unwrap().commit.as_str(),
                it.sightings.len(),
                it.listed,
            )
        })
        .collect();
    assert_eq!(
        told,
        [
            ("2026-12-30/1", Cause::Mistake, "m6", 2, true),
            ("2026-12-30/2", Cause::Mistake, "m3", 1, false),
        ]
    );
    // Twice more, the good commit, then sixteen merges in four steps.
    let first: Vec<_> = trunk.asked.borrow()[..6].to_vec();
    assert_eq!(
        first,
        ["m16 x2", "m0 x1", "m8 x1", "m4 x1", "m6 x1", "m5 x1"]
    );
}

#[test]
fn a_test_that_also_fails_now_and_then_on_good_code_is_unreliable_and_not_a_mistake() {
    let unreliable = Trunk {
        broken: BTreeMap::from([("a", (0, 1))]),
        ..Trunk::default()
    };
    let mut incidents = Vec::new();
    unreliable.judge(
        &night("m4", &[("a", false)]),
        &[earlier("m0", &[("a", true)])],
        &mut incidents,
    );
    assert_eq!(incidents[0].cause, Cause::Sometimes);
    assert_eq!(incidents[0].runs, Some((1, 20)));

    let race = Trunk {
        broken: BTreeMap::from([("a", (3, 1))]),
        ..Trunk::default()
    };
    let mut incidents = Vec::new();
    race.judge(
        &night("m4", &[("a", false)]),
        &[earlier("m0", &[("a", true)])],
        &mut incidents,
    );
    assert_eq!(incidents[0].cause, Cause::Mistake);
    assert_eq!(incidents[0].merge.as_ref().unwrap().commit, "m3");
}

#[test]
fn an_incident_is_told_once_and_closes_when_its_tests_pass() {
    let trunk = Trunk {
        broken: BTreeMap::from([("a", (2, 20))]),
        edited: BTreeSet::from(["z".to_owned()]),
        ..Trunk::default()
    };
    let start = [earlier("m0", &[("a", true)])];
    let mut incidents = Vec::new();
    trunk.judge(&night("m4", &[("a", false)]), &start, &mut incidents);
    trunk.judge(&night("m5", &[("a", false)]), &start, &mut incidents);
    assert_eq!(incidents.len(), 1);
    assert_eq!(incidents[0].fixed, None);

    // A section that broke off proves no repair.
    let mut cut_short = night("m6", &[]);
    cut_short.get_mut(&Section::Kotlin).unwrap().trouble = Some("no memory".to_owned());
    trunk.judge(&cut_short, &start, &mut incidents);
    assert_eq!(incidents[0].fixed, None);

    trunk.judge(&night("m6", &[("a", true)]), &start, &mut incidents);
    let fixed = incidents[0].fixed.as_ref().unwrap();
    assert_eq!((fixed.on, fixed.edited.len()), (TONIGHT, 1));
}

#[test]
fn an_unreliable_test_is_repaired_after_three_clean_nights_in_a_row() {
    let mut trunk = Trunk {
        broken: BTreeMap::from([("a", (0, 1))]),
        ..Trunk::default()
    };
    let start = [earlier("m0", &[("a", true)])];
    let mut incidents = Vec::new();
    trunk.judge(&night("m4", &[("a", false)]), &start, &mut incidents);
    let passes = night("m5", &[("a", true)]);
    trunk.judge(&passes, &start, &mut incidents);
    assert_eq!(incidents[0].clean_nights, 0, "it still fails once in 20");

    trunk.broken.clear();
    for nights in 1..=2 {
        trunk.judge(&passes, &start, &mut incidents);
        assert_eq!(
            (incidents[0].clean_nights, &incidents[0].fixed),
            (nights, &None)
        );
    }
    trunk.judge(&passes, &start, &mut incidents);
    assert!(incidents[0].fixed.is_some());
}

#[test]
fn a_fix_whose_new_test_fails_on_the_code_before_it_is_kept_as_proof() {
    let judged = |title| {
        let trunk = Trunk {
            titles: vec!["feat: it", "feat: it", title],
            // Broken until the fix, which is what `failures_before_fix` sees at m1.
            broken: BTreeMap::from([("new", (0, 20))]),
            edited: BTreeSet::from(["new".to_owned(), "old".to_owned()]),
            ..Trunk::default()
        };
        let mut incidents = Vec::new();
        trunk.judge(
            &night("m2", &[("new", true), ("old", true)]),
            &[earlier("m1", &[("old", true)])],
            &mut incidents,
        );
        incidents
    };
    let [proof] = &judged("fix(realm): it")[..] else {
        panic!("one fix")
    };
    assert_eq!(proof.cause, Cause::Fix);
    assert_eq!(proof.sightings[0].test.unit, "new");
    assert_eq!(proof.proven().len(), 1);
    assert!(judged("feat(realm): it").is_empty());
}

#[test]
fn a_failure_nobody_can_look_into_is_told_unexplained_beside_the_others() {
    let trunk = Trunk {
        titles: vec!["feat: a", "feat: b"],
        broken: BTreeMap::from([("a", (1, 20)), ("b", (1, 20))]),
        broken_build: Some(0),
        ..Trunk::default()
    };
    let mut incidents = Vec::new();
    trunk.judge(
        &night("m1", &[("a", false), ("b", false)]),
        &[earlier("m0", &[("a", true), ("b", true)])],
        &mut incidents,
    );
    assert_eq!(incidents.len(), 2);
    for incident in incidents {
        assert_eq!(incident.cause, Cause::Unexplained);
        assert_eq!(incident.suspects.len(), 1, "the merge it may have been");
    }
}

#[test]
fn the_first_night_has_no_merge_to_blame() {
    let trunk = Trunk {
        broken: BTreeMap::from([("a", (0, 20))]),
        ..Trunk::default()
    };
    let mut incidents = Vec::new();
    trunk.judge(&night("m4", &[("a", false)]), &[], &mut incidents);
    assert_eq!(incidents[0].cause, Cause::Unexplained);
    assert_eq!(incidents[0].merge, None);
}
