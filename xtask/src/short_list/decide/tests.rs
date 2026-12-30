use jiff::civil::date;
use proptest::prelude::*;
use proptest::sample::Index;

use super::*;
use crate::night::incident::{Fixed, Merge, Section, Sighting};
use crate::short_list::file::ShortList;
use crate::short_list::rules::tests::with_core;

const TODAY: Date = date(2026, 12, 30);

fn unit(tests: &[u64], lines: impl IntoIterator<Item = usize>) -> Unit {
    Unit {
        tests: tests
            .iter()
            .enumerate()
            .map(|(index, millis)| (format!("t{index}"), *millis))
            .collect(),
        lines: lines.into_iter().collect(),
    }
}

fn units<const N: usize>(units: [(&str, Unit); N]) -> BTreeMap<String, Unit> {
    units
        .into_iter()
        .map(|(id, unit)| (id.to_owned(), unit))
        .collect()
}

fn core(tests: &[String]) -> TestRules {
    let promises: String = tests
        .iter()
        .map(|test| {
            format!(
                "[[core]]\npart = \"kotlin\"\npromise = \"{test} holds\"\nhurts = \"h\"\ntests = [\"{test}\"]\n"
            )
        })
        .collect();
    with_core(&promises).unwrap()
}

fn seen(unit: &str) -> Sighting {
    Sighting {
        test: TestId {
            unit: unit.to_owned(),
            name: "t0".to_owned(),
        },
        millis: 1,
        message: "expected 1".to_owned(),
        own_check: true,
    }
}

fn mistake(n: u32, days_ago: i64, units: &[&str]) -> Incident {
    Incident {
        id: format!("night/{n}"),
        found: TODAY.saturating_sub(days_ago.days()),
        section: Section::Kotlin,
        commit: "c".to_owned(),
        seed: None,
        cause: Cause::Mistake,
        merge: Some(Merge {
            commit: format!("merge-{n}"),
            number: Some(n),
            title: "feat: it".to_owned(),
        }),
        suspects: Vec::new(),
        runs: None,
        sightings: units.iter().map(|unit| seen(unit)).collect(),
        listed: false,
        fixed: Some(Fixed {
            on: TODAY,
            edited: BTreeSet::new(),
        }),
        clean_nights: 0,
    }
}

fn run(
    rules: &TestRules,
    units: &BTreeMap<String, Unit>,
    previous: &[Place],
    incidents: &[Incident],
) -> Decision {
    decide(Part::Kotlin, rules, units, previous, incidents, TODAY)
}

fn listed(decision: &Decision) -> Vec<(&str, Rule)> {
    decision
        .places
        .iter()
        .map(|place| (place.unit.as_str(), place.rule))
        .collect()
}

fn total(places: &[Place], rule: Option<Rule>) -> u64 {
    places
        .iter()
        .filter(|place| rule.is_none_or(|rule| place.rule == rule))
        .map(|place| place.millis)
        .sum()
}

#[test]
fn breadth_takes_the_unit_that_adds_the_most_lines_for_its_time() {
    let units = units([
        ("wide", unit(&[1000], 0..100)),
        ("inside wide", unit(&[1000], 0..90)),
        ("dear", unit(&[2000, 2000], 100..150)),
        ("small", unit(&[100], 200..203)),
    ]);
    let decision = run(&core(&[]), &units, &[], &[]);
    assert_eq!(
        listed(&decision),
        [("dear", Rule::Breadth), ("wide", Rule::Breadth)],
        "one adds nothing and one next to nothing"
    );
}

#[test]
fn a_unit_with_a_slow_test_gets_no_place_by_itself() {
    let units = units([("slow", unit(&[2001], 0..100))]);
    assert!(run(&core(&[]), &units, &[], &[]).places.is_empty());
    let named = run(&core(&["slow > t0".to_owned()]), &units, &[], &[]);
    assert_eq!(listed(&named), [("slow", Rule::Core)]);
}

#[test]
fn a_core_test_that_is_gone_or_too_slow_is_told_and_not_dropped_in_silence() {
    let units = units([("slow", unit(&[5001], 0..9))]);
    let decision = run(
        &core(&["slow > t0".to_owned(), "gone > t0".to_owned()]),
        &units,
        &[],
        &[],
    );
    assert_eq!(listed(&decision), [("slow", Rule::Core)]);
    let [slow, gone] = &decision.complaints[..] else {
        panic!("{:?}", decision.complaints)
    };
    assert!(slow.contains("slow > t0 takes 5.0 s"), "{slow}");
    assert!(gone.contains("there is no test gone > t0"), "{gone}");
}

/// Four units that together run 40 s and fill nothing, for the cases about earned places.
fn quiet() -> BTreeMap<String, Unit> {
    units([
        ("a", unit(&[1000], [])),
        ("b", unit(&[500], [])),
        ("slow", unit(&[2500], [])),
    ])
}

#[test]
fn a_break_the_list_missed_gives_its_cheapest_witness_a_place_for_60_days() {
    let earned = |days_ago| {
        let decision = run(
            &core(&[]),
            &quiet(),
            &[],
            &[mistake(7, days_ago, &["a", "b"])],
        );
        listed(&decision)
            .into_iter()
            .map(|(unit, rule)| (unit.to_owned(), rule))
            .collect::<Vec<_>>()
    };
    assert_eq!(earned(1), [("b".to_owned(), Rule::Earned)]);
    assert_eq!(earned(59).len(), 1);
    assert!(earned(60).is_empty());
}

#[test]
fn only_a_certain_catch_by_the_test_itself_earns_a_place() {
    type Doubt = fn(&mut Incident);
    let doubts: [(&str, Doubt); 6] = [
        ("not fixed yet", |it| it.fixed = None),
        ("the test was edited with the fix", |it| {
            it.fixed.as_mut().unwrap().edited.insert("b".to_owned());
        }),
        ("a time limit", |it| it.sightings[0].own_check = false),
        ("the list saw it", |it| it.listed = true),
        ("it fails now and then", |it| it.cause = Cause::Sometimes),
        ("the test is slow", |it| {
            it.sightings = vec![seen("slow")];
        }),
    ];
    for (doubt, apply) in doubts {
        let mut incident = mistake(7, 1, &["b"]);
        apply(&mut incident);
        let decision = run(&core(&[]), &quiet(), &[], &[incident]);
        assert!(decision.places.is_empty(), "{doubt}");
    }
}

#[test]
fn the_oldest_earned_place_leaves_when_their_share_is_full() {
    let units: BTreeMap<String, Unit> = (0..5)
        .map(|n| (format!("u{n}"), unit(&[1900; 10], [])))
        .collect();
    let incidents: Vec<Incident> = (0..5)
        .map(|n| mistake(n, 10 - i64::from(n), &[&format!("u{n}")]))
        .collect();
    let decision = run(&core(&[]), &units, &[], &incidents);
    assert_eq!(
        listed(&decision),
        [
            ("u2", Rule::Earned),
            ("u3", Rule::Earned),
            ("u4", Rule::Earned)
        ]
    );
}

#[test]
fn a_newcomer_replaces_a_unit_only_when_it_is_clearly_better() {
    let with = |newcomer: u64| {
        // Both run the same lines, so only one of them is worth a place.
        let units = units([
            ("here", unit(&[1000], 0..100)),
            ("new", unit(&[newcomer], 0..100)),
        ]);
        let before = run(
            &core(&[]),
            &units
                .iter()
                .filter(|(id, _)| *id == "here")
                .map(|(id, unit)| (id.clone(), unit.clone()))
                .collect(),
            &[],
            &[],
        );
        run(&core(&[]), &units, &before.places, &[]).places[0]
            .unit
            .clone()
    };
    assert_eq!(with(850), "here");
    assert_eq!(with(800), "new");
}

#[test]
fn a_unit_on_the_list_stays_when_a_slow_night_puts_it_just_over_the_limit() {
    let on_the_list = |millis: u64| {
        let at = |millis| units([("a", unit(&[millis], 0..100))]);
        let before = run(&core(&[]), &at(1900), &[], &[]);
        !run(&core(&[]), &at(millis), &before.places, &[])
            .places
            .is_empty()
    };
    assert!(on_the_list(2300));
    assert!(!on_the_list(2500));
    // Nobody new gets in that way.
    let new = units([("a", unit(&[2300], 0..100))]);
    assert!(run(&core(&[]), &new, &[], &[]).places.is_empty());
}

#[test]
fn a_test_that_fails_now_and_then_is_held_until_it_is_fixed_unless_it_is_core() {
    let mut flaky = mistake(1, 3, &["a", "b"]);
    flaky.cause = Cause::Sometimes;
    flaky.fixed = None;
    let rules = core(&["a > t0".to_owned()]);
    let held = |incident: &Incident| {
        unreliable(&rules, std::slice::from_ref(incident))
            .into_keys()
            .map(ToString::to_string)
            .collect::<Vec<_>>()
    };
    assert_eq!(held(&flaky), ["b > t0"]);
    flaky.fixed = Some(Fixed {
        on: TODAY,
        edited: BTreeSet::new(),
    });
    assert!(held(&flaky).is_empty());
}

/// How many lines the code of the random facts has.
const LINES: usize = 1_500;

/// Up to 40 units that overlap, together well over the budget. A few hold a slow test: with more of them
/// hardly a unit could be on the list, and the properties would hold for nothing.
fn measured_units() -> impl Strategy<Value = BTreeMap<String, Unit>> {
    let quick = prop::collection::vec(1_u64..1_800, 1..30);
    let slow = prop::option::weighted(0.1, 1_800_u64..2_600);
    let lines = prop::collection::btree_set(0..LINES, 0..200);
    prop::collection::vec((quick, slow, lines), 1..40).prop_map(|units| {
        units
            .into_iter()
            .enumerate()
            .map(|(n, (mut tests, slow, lines))| {
                tests.extend(slow);
                (format!("u{n:02}"), unit(&tests, lines))
            })
            .collect()
    })
}

/// Facts as a night could measure them.
#[derive(Clone, Debug)]
struct Facts {
    units: BTreeMap<String, Unit>,
    core: Vec<String>,
    incidents: Vec<Incident>,
}

fn facts() -> impl Strategy<Value = Facts> {
    let incident = (0_i64..90, prop::collection::vec(any::<Index>(), 1..4));
    (
        measured_units(),
        prop::collection::vec(any::<Index>(), 0..3),
        prop::collection::vec(incident, 0..8),
    )
        .prop_map(|(measured, core, incidents)| {
            let units = measured;
            let ids: Vec<&String> = units.keys().collect();
            Facts {
                core: core
                    .iter()
                    .map(|it| format!("{} > t0", it.get(&ids)))
                    .collect(),
                incidents: incidents
                    .iter()
                    .zip(0..)
                    .map(|((days_ago, seen), n)| {
                        let seen: Vec<&str> = seen.iter().map(|it| it.get(&ids).as_str()).collect();
                        mistake(n, *days_ago, &seen)
                    })
                    .collect(),
                units,
            }
        })
}

fn bytes(decision: Decision) -> String {
    let mut list = ShortList::default();
    list.set(Part::Kotlin, decision.places);
    list.render().unwrap()
}

proptest! {
    // A fixed seed, so a failure is a change of the rules and never of the day.
    #![proptest_config(ProptestConfig {
        cases: 200,
        rng_seed: proptest::test_runner::RngSeed::Fixed(20_261_230),
        failure_persistence: None,
        ..ProptestConfig::default()
    })]

    #[test]
    fn the_same_facts_give_the_same_bytes(facts in facts(), turn in 0..LINES) {
        let rules = core(&facts.core);
        let once = run(&rules, &facts.units, &[], &facts.incidents);
        // Which number a line got and which incident was written first say nothing about the code.
        let renumbered = facts
            .units
            .iter()
            .map(|(id, unit)| {
                let lines = (0..LINES)
                    .filter(|line| {
                        let one: LineSet = [*line].into_iter().collect();
                        one.beyond(&unit.lines) == 0
                    })
                    .map(|line| (line + turn) % LINES)
                    .collect();
                (id.clone(), Unit { tests: unit.tests.clone(), lines })
            })
            .collect();
        let reversed: Vec<Incident> = facts.incidents.iter().rev().cloned().collect();
        let again = run(&rules, &renumbered, &[], &reversed);
        prop_assert_eq!(bytes(once), bytes(again));
    }

    #[test]
    fn no_budget_and_no_share_is_exceeded_and_every_core_unit_is_in(facts in facts()) {
        let rules = core(&facts.core);
        let Decision { places, complaints } = run(&rules, &facts.units, &[], &facts.incidents);
        for test in rules.core_tests(Part::Kotlin) {
            prop_assert!(places.iter().any(|it| it.unit == test.unit && it.rule == Rule::Core));
        }
        prop_assert!(total(&places, Some(Rule::Earned)) <= 60_000);
        let core = total(&places, Some(Rule::Core));
        prop_assert_eq!(core > 80_000, complaints.iter().any(|it| it.contains("more than their 80 s")));
        prop_assert!(total(&places, None) <= core.max(240_000));
    }

    #[test]
    fn one_incident_gives_at_most_one_place(facts in facts()) {
        let rules = core(&facts.core);
        for incident in &facts.incidents {
            let one = run(&rules, &facts.units, &[], std::slice::from_ref(incident));
            let earned = one.places.iter().filter(|it| it.rule == Rule::Earned).count();
            prop_assert!(earned <= 1);
        }
        let all = run(&rules, &facts.units, &[], &facts.incidents);
        let earned = all.places.iter().filter(|it| it.rule == Rule::Earned).count();
        prop_assert!(earned <= facts.incidents.len());
    }

    #[test]
    fn a_tie_goes_to_the_smaller_name_and_stays_there(
        lines in 5_usize..50, millis in 1_u64..2_000, names in prop::collection::btree_set("[a-z]{1,6}", 2..9),
    ) {
        let units: BTreeMap<String, Unit> = names
            .iter()
            .map(|name| (name.clone(), unit(&[millis], 0..lines)))
            .collect();
        let first = run(&core(&[]), &units, &[], &[]);
        prop_assert_eq!(first.places.len(), 1);
        prop_assert_eq!(Some(&first.places[0].unit), names.first());
        let next = run(&core(&[]), &units, &first.places, &[]);
        prop_assert_eq!(first, next);
    }

    /// Up to a tenth quicker or slower is one night's noise. Only the limits stay hard, so no test here
    /// sits close enough to one to cross it.
    #[test]
    fn a_small_change_in_timing_moves_nothing(
        mut calm in measured_units(),
        noise in prop::collection::vec(90_u64..=110, 40),
    ) {
        let near = 1_800..=2_250;
        for unit in calm.values_mut() {
            unit.tests.retain(|_, millis| !near.contains(millis));
            unit.tests.entry("t0".to_owned()).or_insert(500);
        }
        let rules = core(&[]);
        let first = run(&rules, &calm, &[], &[]);
        let mut noisy = calm;
        for (unit, percent) in noisy.values_mut().zip(noise.iter().cycle()) {
            for millis in unit.tests.values_mut() {
                *millis = *millis * percent / 100;
            }
        }
        let next = run(&rules, &noisy, &first.places, &[]);
        prop_assert_eq!(first.places, next.places);
    }
}
