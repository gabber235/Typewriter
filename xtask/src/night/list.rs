//! Writes the short list and the quarantine that follow from the nights so far.

use std::collections::BTreeMap;
use std::fs;

use anyhow::{Context as _, Result};
use jiff::civil::Date;

use super::history::{History, Lines, ListChange, Sections};
use super::incident::Incident;
use crate::Context;
use crate::results::{QUARANTINE, Quarantine};
use crate::short_list::Part;
use crate::short_list::decide::{self, Unit};
use crate::short_list::file::{SHORT_LIST, ShortList};
use crate::short_list::lines::{LineSet, Numbering};
use crate::short_list::rules::TestRules;

pub fn write(ctx: &Context, history: &History) -> Result<()> {
    let nights = history.nights()?;
    let today = *nights.last().context("no night has run yet")?;
    let rules = TestRules::load(ctx)?;
    let recent: Vec<Sections> = nights
        .iter()
        .rev()
        .take(rules.limits.price_nights)
        .map(|night| history.facts(*night))
        .collect::<Result<_>>()?;
    let lines = history.lines(today)?;
    let incidents = history.incidents()?;
    let before = ShortList::load(ctx)?;
    let (list, change) = next(&rules, &recent, &lines, &before, &incidents, today);
    history.save_list_change(today, &change)?;
    fs::write(ctx.root.join(SHORT_LIST), list.render()?)?;
    let held = Quarantine::load(ctx)?;
    let holds = held
        .clone()
        .with_unreliable(decide::unreliable(&rules, &incidents));
    // Written again only when it says something else, so a quiet night commits nothing.
    if holds != held {
        fs::write(ctx.root.join(QUARANTINE), holds.render()?)?;
    }
    Ok(())
}

/// The list after the nights `recent`, newest first.
fn next(
    rules: &TestRules,
    recent: &[Sections],
    lines: &Lines,
    before: &ShortList,
    incidents: &[Incident],
    today: Date,
) -> (ShortList, ListChange) {
    let mut list = before.clone();
    let mut change = ListChange::default();
    for part in Part::ALL {
        let Some(units) = units(part, recent, lines) else {
            // Without a whole night there is nothing to decide with, so the list stays.
            continue;
        };
        let was = before.places(part);
        let decision = decide::decide(part, rules, &units, was, incidents, today);
        let only_in = |these: &[_], those: &[_]| {
            let known = decide::units(those);
            let mut these: Vec<crate::short_list::file::Place> = these.to_vec();
            these.retain(|place| !known.contains(place.unit.as_str()));
            these
        };
        change.joined.insert(part, only_in(&decision.places, was));
        change.left.insert(part, only_in(was, &decision.places));
        change.complaints.extend(decision.complaints);
        list.set(part, decision.places);
    }
    (list, change)
}

/// The Kotlin code that only tests use. The night records its lines, so a change of it finds its tests, but
/// a test that runs more of it proves no more.
const TEST_SUPPORT: &str = "/src/testFixtures/";

/// The units of the last night with the median price of each test, or none when that night did not
/// finish the part.
fn units(part: Part, recent: &[Sections], lines: &Lines) -> Option<BTreeMap<String, Unit>> {
    let of = |sections: &Sections| {
        sections
            .iter()
            .find(|(section, _)| section.short_list() == Some(part))
            .map(|(_, facts)| facts.clone())
            .filter(|facts| facts.trouble.is_none())
    };
    let tonight = of(recent.first()?)?;
    let nights: Vec<_> = recent.iter().filter_map(of).collect();
    let mut numbers = Numbering::default();
    Some(
        tonight
            .units
            .iter()
            .map(|(id, unit)| {
                let tests = unit
                    .tests
                    .keys()
                    .map(|name| {
                        let mut prices: Vec<u64> = nights
                            .iter()
                            .filter_map(|night| Some(night.units.get(id)?.tests.get(name)?.millis))
                            .collect();
                        prices.sort_unstable();
                        (name.clone(), prices[prices.len() / 2])
                    })
                    .collect();
                let mut ran = LineSet::default();
                let own = lines.get(id).into_iter().flatten();
                for (source, rows) in own.filter(|(source, _)| !source.contains(TEST_SUPPORT)) {
                    for row in rows {
                        ran.insert(numbers.number(source, *row));
                    }
                }
                (id.clone(), Unit { tests, lines: ran })
            })
            .collect(),
    )
}

#[cfg(test)]
mod tests {
    use jiff::civil::date;

    use super::*;
    use crate::night::history::{Facts, TestFacts, UnitFacts};
    use crate::night::incident::Section;
    use crate::short_list::rules::tests::with_core;

    fn night(millis: u64, trouble: Option<&str>) -> Sections {
        let test = TestFacts {
            millis,
            failure: None,
        };
        let unit = UnitFacts {
            tests: BTreeMap::from([("t".to_owned(), test)]),
        };
        Sections::from([(
            Section::Kotlin,
            Facts {
                commit: "c".to_owned(),
                seed: None,
                trouble: trouble.map(str::to_owned),
                units: BTreeMap::from([(":a A".to_owned(), unit)]),
            },
        )])
    }

    fn list(recent: &[Sections], before: &ShortList) -> (ShortList, ListChange) {
        let lines = Lines::from([(
            ":a A".to_owned(),
            BTreeMap::from([("A.kt".to_owned(), (1..50).collect())]),
        )]);
        let rules = with_core("").unwrap();
        next(&rules, recent, &lines, before, &[], date(2026, 12, 30))
    }

    #[test]
    fn a_price_is_the_median_of_the_nights_so_one_slow_night_costs_no_place() {
        let nights = [night(9_000, None), night(400, None), night(500, None)];
        let (list, change) = list(&nights, &ShortList::default());
        assert_eq!(list.places(Part::Kotlin)[0].millis, 500);
        assert_eq!(change.joined[&Part::Kotlin].len(), 1);
    }

    /// It counts for a change that edits it, but a test earns no place by running the support of tests.
    #[test]
    fn lines_of_test_support_earn_no_place() {
        let of = |source: &str| {
            let ran = BTreeMap::from([(source.to_owned(), (1..50).collect())]);
            let lines = Lines::from([(":a A".to_owned(), ran)]);
            let rules = with_core("").unwrap();
            let nights = [night(400, None)];
            let before = ShortList::default();
            let (list, _) = next(&rules, &nights, &lines, &before, &[], date(2026, 12, 30));
            list.places(Part::Kotlin).len()
        };
        assert_eq!(of("services/a/src/main/kotlin/A.kt"), 1);
        assert_eq!(of("services/a/src/testFixtures/kotlin/A.kt"), 0);
    }

    #[test]
    fn a_night_that_did_not_finish_changes_nothing() {
        let (before, _) = list(&[night(400, None)], &ShortList::default());
        let (after, change) = list(&[night(0, Some("broke off")), night(400, None)], &before);
        assert_eq!(after, before);
        assert_eq!(change, ListChange::default());
    }
}
