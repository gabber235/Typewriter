//! Tells what a night's failures mean: a test that fails now and then, or a mistake and the merge that
//! brought it. Deterministic but for what the tests do, which it only sees through a [`Lab`].

use std::collections::BTreeSet;

use anyhow::Result;
use jiff::civil::Date;

use super::history::{Facts, Sections};
use super::incident::{Cause, Fixed, Incident, Merge, Section, Sighting};
use crate::process;
use crate::short_list::TestId;

/// How often a failure runs again on the commit it was seen on.
const REPEATS: u32 = 2;
/// How often a test that fails now and then runs on code that was good.
const SEARCH: u32 = 20;
/// On how many nights in a row it must then pass all of them before it counts as repaired.
const CLEAN_NIGHTS: u32 = 3;

/// Runs one test on the code of any commit.
pub trait Lab {
    /// How often `test` failed in `times` runs at `commit`, or none when it does not exist there. Code
    /// that does not build at `commit` is an error.
    fn failures(
        &mut self,
        section: Section,
        test: &TestId,
        commit: &str,
        times: u32,
    ) -> Result<Option<u32>>;

    /// Whether `test` fails at all in up to `times` runs at `commit`. Stops at the first that does.
    fn ever_fails(
        &mut self,
        section: Section,
        test: &TestId,
        commit: &str,
        times: u32,
    ) -> Result<bool>;

    /// The same for the code before `merge` with the test files of `merge`, counting only failures of
    /// the test's own check.
    fn failures_before_fix(
        &mut self,
        section: Section,
        test: &TestId,
        merge: &Merge,
    ) -> Result<u32>;
}

/// What the repository knows about the time between two nights.
pub trait Repository {
    /// The merges after `good` up to `bad`, oldest first.
    fn merges(&self, good: &str, bad: &str) -> Result<Vec<Merge>>;
    /// The units whose files changed between two commits.
    fn edited(&self, from: &str, to: &str) -> Result<BTreeSet<String>>;
    /// The units on the short list at `commit`.
    fn listed(&self, commit: &str) -> Result<BTreeSet<String>>;
}

/// An earlier night, newest first in a slice of them.
pub struct Earlier {
    pub sections: Sections,
}

pub struct Night<'a> {
    pub date: Date,
    pub sections: &'a Sections,
    pub earlier: &'a [Earlier],
}

/// Brings `incidents` up to date with `night`: closes what is repaired and adds what is new.
pub fn judge(
    night: &Night,
    incidents: &mut Vec<Incident>,
    lab: &mut dyn Lab,
    repository: &dyn Repository,
) -> Result<()> {
    close_repaired(night, incidents, lab, repository)?;
    for (section, facts) in night.sections {
        let known: BTreeSet<TestId> = incidents
            .iter()
            .filter(|it| it.section == *section && it.fixed.is_none())
            .flat_map(|it| it.sightings.iter().map(|seen| seen.test.clone()))
            .collect();
        let new: Vec<Sighting> = facts
            .failures()
            .filter(|(test, ..)| !known.contains(test))
            .map(|(test, measured, broken)| Sighting {
                test,
                millis: measured.millis,
                message: broken.message.clone(),
                own_check: broken.own_check,
            })
            .collect();
        for sighting in new {
            let finding = match explain(night, *section, facts, &sighting, lab, repository) {
                Ok(finding) => finding,
                Err(error) if process::interrupted() => return Err(error),
                // One that cannot be looked into does not hide what the others are.
                Err(error) => {
                    eprintln!("cannot find out what broke {}: {error:#}", sighting.test);
                    let suspects = match last_good(night, *section, &sighting.test) {
                        Some(good) => repository.merges(good, &facts.commit)?,
                        None => Vec::new(),
                    };
                    Finding {
                        cause: Cause::Unexplained,
                        merge: None,
                        suspects,
                        runs: None,
                    }
                }
            };
            // Two tests that broke with one merge are one incident.
            let same = incidents.iter_mut().find(|it| {
                it.found == night.date
                    && it.section == *section
                    && it.cause == finding.cause
                    && it.merge.is_some()
                    && it.merge == finding.merge
            });
            let listed = repository.listed(&facts.commit)?;
            let is_listed = listed.contains(&sighting.test.unit);
            if let Some(same) = same {
                same.listed |= is_listed;
                same.sightings.push(sighting);
                continue;
            }
            let id = next_id(night.date, incidents);
            incidents.push(Incident {
                id,
                found: night.date,
                section: *section,
                commit: facts.commit.clone(),
                seed: facts.seed.clone(),
                cause: finding.cause,
                merge: finding.merge,
                suspects: finding.suspects,
                runs: finding.runs,
                sightings: vec![sighting],
                listed: is_listed,
                fixed: None,
                clean_nights: 0,
            });
        }
        proven_fixes(night, *section, facts, incidents, lab, repository)?;
    }
    Ok(())
}

fn next_id(date: Date, incidents: &[Incident]) -> String {
    let last = incidents
        .iter()
        .filter_map(|it| it.id.strip_prefix(&format!("{date}/"))?.parse::<u32>().ok())
        .max();
    format!("{date}/{}", last.unwrap_or(0) + 1)
}

fn close_repaired(
    night: &Night,
    incidents: &mut [Incident],
    lab: &mut dyn Lab,
    repository: &dyn Repository,
) -> Result<()> {
    for incident in incidents
        .iter_mut()
        .filter(|it| it.fixed.is_none() && it.cause != Cause::Fix)
    {
        // A section that did not finish says nothing about a test that is missing from it.
        let Some(facts) = night
            .sections
            .get(&incident.section)
            .filter(|facts| facts.trouble.is_none())
        else {
            continue;
        };
        let fails = incident.sightings.iter().any(|seen| {
            facts
                .test(&seen.test)
                .is_some_and(|test| test.failure.is_some())
        });
        if fails {
            incident.clean_nights = 0;
            continue;
        }
        if incident.cause == Cause::Sometimes {
            // Passing once is what it does most of the time anyway.
            let mut clean = true;
            for seen in &incident.sightings {
                clean = clean
                    && match lab.ever_fails(incident.section, &seen.test, &facts.commit, SEARCH) {
                        Ok(fails) => !fails,
                        Err(error) if process::interrupted() => return Err(error),
                        Err(error) => {
                            eprintln!("cannot tell whether {} is repaired: {error:#}", seen.test);
                            false
                        }
                    };
            }
            incident.clean_nights = if clean { incident.clean_nights + 1 } else { 0 };
            if incident.clean_nights < CLEAN_NIGHTS {
                continue;
            }
        }
        incident.fixed = Some(Fixed {
            on: night.date,
            edited: repository.edited(&incident.commit, &facts.commit)?,
        });
    }
    Ok(())
}

struct Finding {
    cause: Cause,
    merge: Option<Merge>,
    suspects: Vec<Merge>,
    runs: Option<(u32, u32)>,
}

fn explain(
    night: &Night,
    section: Section,
    facts: &Facts,
    sighting: &Sighting,
    lab: &mut dyn Lab,
    repository: &dyn Repository,
) -> Result<Finding> {
    let test = &sighting.test;
    let good = last_good(night, section, test);
    let merges = match good {
        Some(good) => repository.merges(good, &facts.commit)?,
        None => Vec::new(),
    };
    let unexplained = |merges: Vec<Merge>, runs| Finding {
        cause: Cause::Unexplained,
        merge: None,
        suspects: merges,
        runs,
    };
    if !section.repeats(test) {
        return Ok(unexplained(merges, None));
    }
    let again = lab
        .failures(section, test, &facts.commit, REPEATS)?
        .unwrap_or(0);
    let always = again == REPEATS;
    let seen = (again + 1, REPEATS + 1);
    let Some(good) = good else {
        // The first night has nothing to compare with, but one that passes again is unreliable.
        return Ok(if always {
            unexplained(merges, Some(seen))
        } else {
            Finding {
                cause: Cause::Sometimes,
                ..unexplained(merges, Some(seen))
            }
        });
    };
    let times = if always { 1 } else { SEARCH };
    let before = lab.failures(section, test, good, times)?.unwrap_or(0);
    if before > 0 {
        return Ok(if always {
            // It passed there once, so what broke it is not in the code.
            unexplained(Vec::new(), Some(seen))
        } else {
            Finding {
                cause: Cause::Sometimes,
                ..unexplained(Vec::new(), Some((before, SEARCH)))
            }
        });
    }
    let guilty = halve(&merges, |merge| {
        lab.ever_fails(section, test, &merge.commit, times)
    })?;
    Ok(match guilty {
        Some(merge) => Finding {
            cause: Cause::Mistake,
            merge: Some(merge.clone()),
            suspects: Vec::new(),
            runs: (!always).then_some(seen),
        },
        None => unexplained(merges, Some(seen)),
    })
}

/// The commit of the last night this section finished and `test` did not fail.
fn last_good<'a>(night: &'a Night, section: Section, test: &TestId) -> Option<&'a str> {
    night
        .earlier
        .iter()
        .filter_map(|night| night.sections.get(&section))
        .filter(|facts| facts.trouble.is_none())
        .find(|facts| facts.test(test).is_none_or(|it| it.failure.is_none()))
        .map(|facts| facts.commit.as_str())
}

/// The first of `merges` that is bad, where everything before it is good. The last is bad already.
fn halve(merges: &[Merge], mut bad: impl FnMut(&Merge) -> Result<bool>) -> Result<Option<&Merge>> {
    let Some(last) = merges.len().checked_sub(1) else {
        return Ok(None);
    };
    let (mut low, mut high) = (0, last);
    while low < high {
        let middle = (low + high) / 2;
        // Code that does not build cannot be judged; the search goes on after it.
        if bad(&merges[middle]).unwrap_or(false) {
            high = middle;
        } else {
            low = middle + 1;
        }
    }
    Ok(merges.get(low))
}

/// A `fix` merge whose new test fails on the code before it: that test would have caught the mistake.
fn proven_fixes(
    night: &Night,
    section: Section,
    facts: &Facts,
    incidents: &mut Vec<Incident>,
    lab: &mut dyn Lab,
    repository: &dyn Repository,
) -> Result<()> {
    let Some(before) = night
        .earlier
        .first()
        .and_then(|earlier| earlier.sections.get(&section))
        .filter(|before| before.trouble.is_none())
    else {
        return Ok(());
    };
    if section.short_list().is_none() {
        return Ok(());
    }
    let mut previous = before.commit.clone();
    for merge in repository.merges(&before.commit, &facts.commit)? {
        let from = std::mem::replace(&mut previous, merge.commit.clone());
        if !merge.title.starts_with("fix") || incidents.iter().any(|it| it.origin() == merge.commit)
        {
            continue;
        }
        let mut sightings = Vec::new();
        for unit in repository.edited(&from, &merge.commit)? {
            let tests = facts.units.get(&unit).into_iter().flat_map(|it| &it.tests);
            for (name, measured) in tests.filter(|(_, it)| it.failure.is_none()) {
                let test = TestId {
                    unit: unit.clone(),
                    name: name.clone(),
                };
                if before.test(&test).is_none()
                    // Code before the fix may not build with its tests; that proves nothing.
                    && lab.failures_before_fix(section, &test, &merge).unwrap_or(0) > 0
                {
                    sightings.push(Sighting {
                        test,
                        millis: measured.millis,
                        message: String::new(),
                        own_check: true,
                    });
                }
            }
        }
        if !sightings.is_empty() {
            let id = next_id(night.date, incidents);
            incidents.push(Incident {
                id,
                found: night.date,
                section,
                commit: facts.commit.clone(),
                seed: facts.seed.clone(),
                cause: Cause::Fix,
                merge: Some(merge),
                suspects: Vec::new(),
                runs: None,
                sightings,
                listed: false,
                fixed: Some(Fixed {
                    on: night.date,
                    edited: BTreeSet::new(),
                }),
                clean_nights: 0,
            });
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests;
