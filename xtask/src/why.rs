//! `cargo xtask why <test>`: whether a test is on the short list, by which rule, and what it costs. Also
//! `cargo xtask core propose`, which helps a person choose the tests that prove a promise.

use std::collections::BTreeMap;

use anyhow::{Result, bail};
use clap::Subcommand;

use crate::night::history::{Facts, History, Lines, Sections};
use crate::night::incident::Incident;
use crate::results::Quarantine;
use crate::short_list::file::{Rule, ShortList};
use crate::short_list::lines::{LineSet, Numbering};
use crate::short_list::rules::{Promise, TestRules};
use crate::short_list::{Part, TestId};
use crate::{Context, ready};

pub fn run(ctx: &Context, wanted: &str) -> Result<()> {
    let history = History::fetched(ctx);
    let sections = last_night(&history)?;
    let rules = TestRules::load(ctx)?;
    let list = ShortList::load(ctx)?;
    let quarantine = Quarantine::load(ctx)?;
    let mut units: BTreeMap<String, Part> = BTreeMap::new();
    for part in Part::ALL {
        units.extend(
            ready::known_units(ctx, part)?
                .into_iter()
                .map(|it| (it, part)),
        );
    }
    let (unit, name) = wanted.split_once(" > ").unwrap_or((wanted, ""));
    let mut found: Vec<(&String, Part)> = units
        .iter()
        .filter(|(id, _)| id.contains(unit))
        .map(|(id, part)| (id, *part))
        .collect();
    // The full name of one is part of another's.
    if let Some(exact) = found
        .iter()
        .find(|(id, _)| *id == unit || id.ends_with(&format!(".{unit}")))
    {
        found = vec![*exact];
    }
    let (unit, part) = match found[..] {
        [one] => one,
        [] => bail!("no Kotlin test class or panel test file has {unit:?} in its name"),
        _ => {
            let names: Vec<&str> = found.iter().take(10).map(|(id, _)| id.as_str()).collect();
            bail!(
                "{} have {unit:?} in their name:\n  {}",
                found.len(),
                names.join("\n  ")
            );
        }
    };
    let incidents = history.incidents()?;
    print!(
        "{}",
        explain(&Known {
            unit,
            name,
            part,
            rules: &rules,
            list: &list,
            quarantine: &quarantine,
            night: facts_of(&sections, part),
            incidents: &incidents
        })
    );
    Ok(())
}

fn last_night(history: &History) -> Result<Sections> {
    match history.nights()?.last() {
        Some(night) => history.facts(*night),
        None => Ok(Sections::new()),
    }
}

fn facts_of(sections: &Sections, part: Part) -> Option<&Facts> {
    sections
        .iter()
        .find(|(section, _)| section.short_list() == Some(part))
        .map(|(_, facts)| facts)
}

struct Known<'a> {
    unit: &'a str,
    /// Empty when only the unit was asked for.
    name: &'a str,
    part: Part,
    rules: &'a TestRules,
    list: &'a ShortList,
    quarantine: &'a Quarantine,
    night: Option<&'a Facts>,
    incidents: &'a [Incident],
}

fn explain(it: &Known) -> String {
    let mut lines = vec![it.unit.to_owned()];
    let promises: Vec<&Promise> = it
        .rules
        .promises(it.part)
        .filter(|promise| promise.tests.iter().any(|test| test.unit == it.unit))
        .collect();
    let place = it
        .list
        .places(it.part)
        .iter()
        .find(|place| place.unit == it.unit);
    lines.push(match place {
        Some(place) => {
            const TOUCHED: &str = "after every merge and before one that changes what it ran,";
            let (when, rule) = match place.rule {
                Rule::Core => ("before every merge", "core, a person chose it for"),
                Rule::Earned => (TOUCHED, "it earned its place"),
                Rule::Breadth => (TOUCHED, "breadth"),
            };
            format!(
                "Runs {when} since {}: {rule}: {}. Costs {:.1} s.",
                place.since,
                place.why,
                place.millis as f64 / 1000.0
            )
        }
        None if !promises.is_empty() => "Runs before every merge: a person chose it.".to_owned(),
        None => "Runs at night, before a release, and in a change that edits it.".to_owned(),
    });
    for promise in promises {
        lines.push(format!(
            "It proves: {} Who is hurt when it fails: {}",
            promise.promise, promise.hurts
        ));
    }
    let measured = it.night.and_then(|night| night.units.get(it.unit));
    match measured {
        None => lines.push(
            "No night has measured it yet, so it cannot be on the list by itself.".to_owned(),
        ),
        Some(measured) => {
            let limit = u64::from(it.rules.limits.automatic_test_seconds) * 1000;
            let slow = measured.tests.iter().max_by_key(|(_, test)| test.millis);
            if let Some((name, test)) =
                slow.filter(|(_, test)| place.is_none() && test.millis > limit)
            {
                lines.push(format!(
                    "It cannot get a place by itself: \"{name}\" takes {:.1} s and the limit is {} s.",
                    test.millis as f64 / 1000.0,
                    it.rules.limits.automatic_test_seconds
                ));
            } else if place.is_none() {
                lines.push(
                    "What it runs is on the list already, or others run more for their time."
                        .to_owned(),
                );
            }
            for (name, test) in measured
                .tests
                .iter()
                .filter(|(name, _)| !it.name.is_empty() && name.contains(it.name))
            {
                lines.push(format!(
                    "\"{name}\": {:.1} s, {} last night.",
                    test.millis as f64 / 1000.0,
                    if test.failure.is_some() {
                        "failed"
                    } else {
                        "passed"
                    }
                ));
            }
            for name in measured.tests.keys() {
                let test = TestId {
                    unit: it.unit.to_owned(),
                    name: name.clone(),
                };
                if it.quarantine.holds(&test) {
                    lines.push(format!(
                        "\"{name}\" is in quarantine: it runs and blocks nobody."
                    ));
                }
            }
        }
    }
    let seen: Vec<&str> = it
        .incidents
        .iter()
        .filter(|incident| {
            incident
                .sightings
                .iter()
                .any(|seen| seen.test.unit == it.unit)
        })
        .map(|incident| incident.id.as_str())
        .collect();
    if !seen.is_empty() {
        lines.push(format!("It saw these breaks: {}.", seen.join(", ")));
    }
    lines.join("\n") + "\n"
}

#[derive(Subcommand)]
pub enum CoreCommand {
    /// Lists the tests that would prove the most by themselves, for a person to choose core tests from.
    /// Writes nothing: only the maintainer decides what is core.
    Propose,
}

/// How many tests of each part a proposal names.
const PROPOSED: usize = 15;

pub fn core(ctx: &Context, command: &CoreCommand) -> Result<()> {
    let CoreCommand::Propose = command;
    let history = History::fetched(ctx);
    let Some(night) = history.nights()?.last().copied() else {
        bail!("no night has measured anything yet, so there is nothing to propose from");
    };
    let (sections, lines) = (history.facts(night)?, history.lines(night)?);
    let rules = TestRules::load(ctx)?;
    let incidents = history.incidents()?;
    for part in Part::ALL {
        println!("{part}: units that alone run the most lines, measured {night}");
        let Some(facts) = facts_of(&sections, part) else {
            println!("  that night did not run this part");
            continue;
        };
        for line in proposals(part, facts, &lines, &rules, &incidents) {
            println!("  {line}");
        }
    }
    println!(
        "A core test proves a promise a person makes, so ask the maintainer. Name the promise, who is hurt \
         when it breaks and at most two tests."
    );
    Ok(())
}

fn proposals(
    part: Part,
    facts: &Facts,
    lines: &Lines,
    rules: &TestRules,
    incidents: &[Incident],
) -> Vec<String> {
    let mut numbers = Numbering::default();
    let core: Vec<&str> = rules
        .core_tests(part)
        .iter()
        .map(|it| it.unit.as_str())
        .collect();
    let limit = u64::from(rules.limits.core_test_seconds) * 1000;
    let mut found: Vec<(usize, usize, &str, u64)> = facts
        .units
        .iter()
        .filter(|(unit, _)| !core.contains(&unit.as_str()))
        .filter(|(_, it)| it.tests.values().all(|test| test.millis <= limit))
        .map(|(unit, it)| {
            let mut ran = LineSet::default();
            for (source, rows) in lines.get(unit).into_iter().flatten() {
                for row in rows {
                    ran.insert(numbers.number(source, *row));
                }
            }
            let caught = incidents
                .iter()
                .filter(|it| it.proven().iter().any(|seen| seen.test.unit == *unit))
                .count();
            let millis = it.tests.values().map(|test| test.millis).sum();
            (
                caught,
                ran.beyond(&LineSet::default()),
                unit.as_str(),
                millis,
            )
        })
        .collect();
    found.sort_by(|a, b| (b.0, b.1).cmp(&(a.0, a.1)).then(a.2.cmp(b.2)));
    found
        .into_iter()
        .take(PROPOSED)
        .map(|(caught, ran, unit, millis)| {
            let listed = match caught {
                0 => String::new(),
                1 => ", caught 1 real mistake".to_owned(),
                more => format!(", caught {more} real mistakes"),
            };
            format!(
                "{unit}: {ran} lines, {:.1} s{listed}",
                millis as f64 / 1000.0
            )
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::measured::Ran;
    use crate::short_list::file::Place;
    use crate::short_list::rules::tests::with_core;

    fn facts(tests: &[(&str, u64)]) -> Facts {
        let mut facts = Facts::default();
        for (test, millis) in tests {
            facts.add(Ran {
                test: TestId::try_from((*test).to_owned()).unwrap(),
                millis: *millis,
                failure: None,
            });
        }
        facts
    }

    fn told(list: &ShortList, night: &Facts, unit: &str) -> String {
        let rules = with_core("").unwrap();
        explain(&Known {
            unit,
            name: "",
            part: Part::Kotlin,
            rules: &rules,
            list,
            quarantine: &Quarantine::default(),
            night: Some(night),
            incidents: &[],
        })
    }

    #[test]
    fn a_place_says_its_rule_and_its_price_and_a_slow_test_why_it_has_none() {
        let night = facts(&[(":a A > t", 400), (":a Slow > search", 2_500)]);
        let mut list = ShortList::default();
        list.set(
            Part::Kotlin,
            vec![Place {
                unit: ":a A".to_owned(),
                millis: 400,
                rule: Rule::Breadth,
                why: "ran 90 lines no other unit here ran".to_owned(),
                since: "2026-12-30".parse().unwrap(),
            }],
        );
        assert_eq!(
            told(&list, &night, ":a A"),
            ":a A\nRuns after every merge and before one that changes what it ran, since 2026-12-30: \
             breadth: ran 90 lines no other unit here ran. Costs 0.4 s.\n"
        );
        let slow = told(&list, &night, ":a Slow");
        assert!(slow.contains("Runs at night"), "{slow}");
        assert!(
            slow.contains("\"search\" takes 2.5 s and the limit is 2 s"),
            "{slow}"
        );
    }

    #[test]
    fn a_proposal_puts_what_caught_mistakes_and_runs_the_most_first_and_leaves_slow_ones_out() {
        let night = facts(&[(":a A > t", 10), (":a B > t", 10), (":a Slow > t", 9_000)]);
        let lines = Lines::from([
            (
                ":a A".to_owned(),
                BTreeMap::from([("x.kt".to_owned(), vec![1])]),
            ),
            (
                ":a B".to_owned(),
                BTreeMap::from([("x.kt".to_owned(), vec![1, 2])]),
            ),
        ]);
        let rules = with_core("").unwrap();
        assert_eq!(
            proposals(Part::Kotlin, &night, &lines, &rules, &[]),
            [":a B: 2 lines, 0.0 s", ":a A: 1 lines, 0.0 s"]
        );
    }
}
