//! What the night says in Discord: nothing on a good night, and else each break in words complete enough
//! to hand to an agent.

use jiff::civil::Date;
use serde_json::{Value, json};

use super::history::{ListChange, Sections};
use super::incident::{Cause, Incident, Merge, Sighting};

/// Discord refuses a longer message.
const LONGEST: usize = 2_000;
/// How much of a failure's own words fits beside the rest.
const EXCERPT: usize = 240;

/// The message of `night`, or none when nothing broke, nothing was repaired and nobody has to decide
/// anything. `before` are the sections of the night before, to notice one that is missing.
pub fn message(
    night: Date,
    sections: &Sections,
    before: &Sections,
    incidents: &[Incident],
    list: &ListChange,
) -> Option<Value> {
    let new: Vec<&Incident> = incidents
        .iter()
        .filter(|it| it.found == night && it.cause != Cause::Fix)
        .collect();
    let mut parts = Vec::new();
    for (section, facts) in sections {
        if let Some(trouble) = &facts.trouble {
            parts.push(format!(
                "**The {} part did not finish**, so its tests prove nothing tonight: {}",
                section.name(),
                excerpt(trouble)
            ));
        }
    }
    for section in before.keys().filter(|it| !sections.contains_key(it)) {
        parts.push(format!(
            "**The {} part did not run.** Look at its job on GitHub.",
            section.name()
        ));
    }
    parts.extend(new.iter().map(|incident| broken(incident)));
    parts.extend(
        list.complaints
            .iter()
            .map(|it| format!("**The short list needs a person:** {it}.")),
    );
    parts.extend(
        incidents
            .iter()
            .filter(|it| it.cause != Cause::Fix)
            .filter(|it| it.fixed.as_ref().is_some_and(|fixed| fixed.on == night))
            .map(repaired),
    );
    if parts.is_empty() {
        return None;
    }
    let title = match new.len() {
        0 => format!("Night of {night}"),
        1 => format!("Night of {night}: 1 thing broke"),
        many => format!("Night of {night}: {many} things broke"),
    };
    // A test's name can hold an `@`, which must not call anybody.
    Some(json!({
        "content": fitting(&title, &parts),
        "allowed_mentions": { "parse": [] },
    }))
}

fn fitting(title: &str, parts: &[String]) -> String {
    let mut text = format!("**{title}**");
    for (index, part) in parts.iter().enumerate() {
        let rest = parts.len() - index;
        let more =
            format!("\n\nAnd {rest} more, in `incidents.json` on the `test-history` branch.");
        let last = if rest == 1 { 0 } else { more.chars().count() };
        if text.chars().count() + part.chars().count() + 2 + last > LONGEST {
            text.push_str(&more);
            break;
        }
        text.push_str("\n\n");
        text.push_str(part);
    }
    text
}

fn broken(incident: &Incident) -> String {
    let Some(first) = incident.sightings.first() else {
        return format!("**Incident {} names no test.**", incident.id);
    };
    let mut lines = vec![what(incident, first)];
    lines.push(format!("Test: `{}`{}", first.test, others(incident)));
    if !first.message.trim().is_empty() {
        lines.push(format!("It says: {}", excerpt(&first.message)));
    }
    if !incident.suspects.is_empty() {
        let suspects: Vec<String> = incident.suspects.iter().map(titled).collect();
        lines.push(format!(
            "Merged since it last passed: {}",
            suspects.join(", ")
        ));
    }
    lines.push(format!(
        "Repeat it: `cargo xtask test --night {}`",
        incident.id
    ));
    lines.extend(consequence(incident));
    lines.join("\n")
}

/// What broke, in one sentence.
fn what(incident: &Incident, first: &Sighting) -> String {
    let name = &first.test.name;
    match (incident.cause, &incident.merge) {
        (Cause::Mistake, Some(merge)) => {
            let how = match incident.runs {
                Some((failed, runs)) => format!(" in {failed} of {runs} runs"),
                None => String::new(),
            };
            format!("**{} broke \"{name}\"**{how}.", titled(merge))
        }
        (Cause::Sometimes, _) => {
            let runs = incident.runs.map_or_else(String::new, |(failed, runs)| {
                format!(" ({failed} of {runs} runs)")
            });
            format!("**\"{name}\" fails now and then{runs}**, also on code that was good.")
        }
        _ => format!("**\"{name}\" fails**, and the night could not tell which merge did it."),
    }
}

fn others(incident: &Incident) -> String {
    match incident.sightings.len() - 1 {
        0 => String::new(),
        1 => " and 1 other test".to_owned(),
        more => format!(" and {more} other tests"),
    }
}

/// What the list does about it.
fn consequence(incident: &Incident) -> Option<String> {
    let text = match incident.cause {
        Cause::Sometimes => {
            "It is in quarantine now unless it is a core test: it still runs, it blocks nobody, and no \
             release goes out while it is there."
        }
        Cause::Mistake if incident.listed => {
            "A test on the short list sees this, so ask why it could merge."
        }
        Cause::Mistake if incident.section.short_list().is_some() => {
            "The short list missed this. Once it is fixed, the cheapest test that saw it joins the list \
             for 60 days."
        }
        _ => return None,
    };
    Some(text.to_owned())
}

fn repaired(incident: &Incident) -> String {
    let test = incident
        .sightings
        .first()
        .map_or_else(|| incident.id.clone(), |seen| seen.test.to_string());
    format!("Fixed: `{test}` passes again (incident {}).", incident.id)
}

fn titled(merge: &Merge) -> String {
    format!("{merge} ({})", merge.title)
}

/// The first words of `text` on one line.
fn excerpt(text: &str) -> String {
    let line = text.split_whitespace().collect::<Vec<_>>().join(" ");
    if line.chars().count() <= EXCERPT {
        return line;
    }
    let short: String = line.chars().take(EXCERPT).collect();
    format!("{short}…")
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeSet;

    use jiff::civil::date;

    use super::*;
    use crate::night::history::Facts;
    use crate::night::incident::{Fixed, Section};
    use crate::short_list::TestId;

    const NIGHT: Date = date(2026, 12, 30);

    fn incident(cause: Cause) -> Incident {
        Incident {
            id: "2026-12-30/1".to_owned(),
            found: NIGHT,
            section: Section::Kotlin,
            commit: "c".to_owned(),
            seed: None,
            cause,
            merge: Some(Merge {
                commit: "abc".to_owned(),
                number: Some(731),
                title: "feat(realm): keep it".to_owned(),
            }),
            suspects: Vec::new(),
            runs: None,
            sightings: vec![Sighting {
                test: TestId {
                    unit: ":realm a.OwnersTest".to_owned(),
                    name: "a page has one owner".to_owned(),
                },
                millis: 10,
                message: "expected 1\n  but was 2".to_owned(),
                own_check: true,
            }],
            listed: false,
            fixed: None,
            clean_nights: 0,
        }
    }

    fn said(incidents: &[Incident]) -> Option<String> {
        let empty = Sections::new();
        message(NIGHT, &empty, &empty, incidents, &ListChange::default())
            .map(|it| it["content"].as_str().unwrap().to_owned())
    }

    #[test]
    fn a_good_night_says_nothing() {
        let mut old = incident(Cause::Mistake);
        old.found = date(2026, 12, 29);
        assert_eq!(said(&[]), None);
        assert_eq!(said(&[old, incident(Cause::Fix)]), None);
    }

    #[test]
    fn a_mistake_names_the_test_the_merge_and_how_to_repeat_it() {
        assert_eq!(
            said(&[incident(Cause::Mistake)]).unwrap(),
            "**Night of 2026-12-30: 1 thing broke**\n\n\
             **#731 (feat(realm): keep it) broke \"a page has one owner\"**.\n\
             Test: `:realm a.OwnersTest > a page has one owner`\n\
             It says: expected 1 but was 2\n\
             Repeat it: `cargo xtask test --night 2026-12-30/1`\n\
             The short list missed this. Once it is fixed, the cheapest test that saw it joins the list \
             for 60 days."
        );
    }

    #[test]
    fn a_repair_is_one_line() {
        let mut fixed = incident(Cause::Mistake);
        fixed.found = date(2026, 12, 29);
        fixed.id = "2026-12-29/1".to_owned();
        fixed.fixed = Some(Fixed {
            on: NIGHT,
            edited: BTreeSet::new(),
        });
        assert_eq!(
            said(&[fixed]).unwrap(),
            "**Night of 2026-12-30**\n\n\
             Fixed: `:realm a.OwnersTest > a page has one owner` passes again (incident 2026-12-29/1)."
        );
    }

    #[test]
    fn a_part_that_did_not_finish_or_did_not_run_is_told() {
        let facts = |trouble: Option<&str>| Facts {
            trouble: trouble.map(str::to_owned),
            ..Facts::default()
        };
        let tonight = Sections::from([(Section::Panel, facts(Some("no space left")))]);
        let before = Sections::from([(Section::Panel, facts(None)), (Section::Scale, facts(None))]);
        let text = message(NIGHT, &tonight, &before, &[], &ListChange::default()).unwrap();
        let text = text["content"].as_str().unwrap();
        assert!(text.contains("The panel part did not finish"), "{text}");
        assert!(text.contains("no space left"), "{text}");
        assert!(text.contains("The scale part did not run"), "{text}");
    }

    #[test]
    fn a_bad_night_still_fits_and_says_how_much_is_left_out() {
        let many: Vec<Incident> = (0..40).map(|_| incident(Cause::Mistake)).collect();
        let text = said(&many).unwrap();
        assert!(text.chars().count() <= LONGEST);
        assert!(text.contains("40 things broke"));
        let told = text.matches("Repeat it").count();
        assert!(text.contains(&format!("And {} more", 40 - told)), "{text}");
    }
}
