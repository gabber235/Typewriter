//! Discord gets a short report followed by one block to copy. A good night stays quiet.

use jiff::civil::Date;
use serde_json::{Value, json};

use super::history::{ListChange, Sections};
use super::incident::{Cause, Incident, Section, Sighting, is_only_of_the_night};
use crate::cluster::report::Report;
use crate::e2e::Stage;

// All text displays share one limit. Count UTF-16 units so a supplementary character always fits.
// https://docs.discord.com/developers/components/reference#text-display
const LIMIT: usize = 4000;

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Kind {
    Failed,
    Incomplete,
    Timeout,
    Intermittent,
    Review,
    Fixed,
}

impl Kind {
    fn title(self) -> &'static str {
        match self {
            Self::Failed => "Failed",
            Self::Incomplete => "Did not finish",
            Self::Timeout => "Timed out",
            Self::Intermittent => "Intermittent failures",
            Self::Review => "Short list",
            Self::Fixed => "Fixed",
        }
    }
}

struct Finding {
    kind: Kind,
    line: String,
    detail: String,
}

pub fn message(
    night: Date,
    sections: &Sections,
    before: &Sections,
    incidents: &[Incident],
    list: &ListChange,
    run: Option<&str>,
) -> Option<Value> {
    let mut findings = Vec::new();
    for (&section, facts) in sections {
        let Some(reason) = &facts.trouble else {
            continue;
        };
        let (line, detail) = match section {
            Section::JourneysGame if reason.starts_with("oldest-paper") => {
                let passed = facts
                    .units
                    .values()
                    .flat_map(|u| u.tests.values())
                    .filter(|test| test.failure.is_none())
                    .count();
                let mut line = "The oldest Paper check".to_owned();
                if passed > 0 {
                    let noun = if passed == 1 { "test" } else { "tests" };
                    line.push_str(&format!(". {passed} game {noun} passed."));
                }
                (line, "Check oldest-paper in journeys-game.".to_owned())
            }
            Section::Desktop if reason.contains("wrote no") => (
                "Desktop app (no report)".to_owned(),
                "The desktop job wrote no report.".to_owned(),
            ),
            _ => (
                label(section).to_owned(),
                match Stage::named_in(reason).filter(|_| section.holds_secrets()) {
                    Some(stage) => {
                        let step = match facts.cluster.as_ref().and_then(Report::stopped_in) {
                            Some(step) => format!(", in {step}"),
                            None => String::new(),
                        };
                        format!(
                            "The {} job stopped while {}{step}.",
                            section.name(),
                            stage.says()
                        )
                    }
                    None => format!("The {} job stopped early.", section.name()),
                },
            ),
        };
        findings.push(Finding {
            kind: Kind::Incomplete,
            line,
            detail,
        });
    }
    for &section in before.keys().filter(|key| !sections.contains_key(key)) {
        findings.push(Finding {
            kind: Kind::Incomplete,
            line: format!("{}. No results.", label(section)),
            detail: format!("Check why {} returned no results.", section.name()),
        });
    }
    for item in incidents.iter().filter(|i| i.cause != Cause::Fix) {
        if item.fixed.as_ref().is_some_and(|fix| fix.on == night) {
            findings.push(Finding {
                kind: Kind::Fixed,
                line: format!("{} ({})", subject(item), item.id),
                detail: String::new(),
            });
        } else if item.found == night {
            findings.push(failure(item));
        }
    }
    for complaint in &list.complaints {
        findings.push(Finding {
            kind: Kind::Review,
            line: review(complaint),
            detail: complaint.clone(),
        });
    }
    findings.sort_by_key(|item| item.kind);
    let commit = sections.values().next().map(|facts| facts.commit.as_str());
    render(night, &findings, run, commit)
}

fn render(
    night: Date,
    findings: &[Finding],
    run: Option<&str>,
    commit: Option<&str>,
) -> Option<Value> {
    let first = findings.first()?;
    let color = match first.kind {
        Kind::Failed => 0xef6461,
        Kind::Fixed => 0x45b887,
        _ => 0xf0ad43,
    };
    let active = findings.partition_point(|item| item.kind != Kind::Fixed);
    let mut title = match active {
        0 => format!("{} fixed", findings.len()),
        1 => "1 thing to check".to_owned(),
        n => format!("{n} things to check"),
    };
    if active > 0 && active < findings.len() {
        title.push_str(&format!(", {} fixed", findings.len() - active));
    }
    let mut heading = format!("## {title}\n{}", night.strftime("%-d %b %Y"));
    let run = run.filter(|run| {
        run.starts_with("https://") && run.len() <= 300 && !run.contains(['\n', '`', ')'])
    });
    if let Some(run) = run {
        heading.push_str(&format!("   [Open run]({run})"));
    }
    let mut summary = String::new();
    // Leave room for the run link, commit and history pointer even on the busiest night.
    for (index, item) in findings.iter().enumerate() {
        let group = if index == 0 || findings[index - 1].kind != item.kind {
            format!("\n**{}**\n", item.kind.title())
        } else {
            String::new()
        };
        let row = format!("{group}{}\n", item.line);
        if size(&summary) + size(&row) > 2500 {
            let omitted = findings.len() - index;
            summary.push_str(&format!("\n{omitted} more in test-history for {night}."));
            break;
        }
        summary.push_str(&row);
    }
    let remaining = LIMIT - size(&heading) - size(&summary);
    let mut components = vec![json!({
        "type": 17, "accent_color": color,
        "components": [display(&heading), {"type": 14}, display(summary.trim())]
    })];
    if active > 0 {
        components.push(display(&copy_block(
            night,
            run,
            commit,
            &findings[..active],
            remaining,
        )));
    }
    Some(json!({"flags": 1 << 15, "components": components, "allowed_mentions": {"parse": []}}))
}

fn copy_block(
    night: Date,
    run: Option<&str>,
    commit: Option<&str>,
    items: &[Finding],
    remaining: usize,
) -> String {
    let mut block = "**Copy for your agent**\n```\nFix these nightly issues.".to_owned();
    if let Some(run) = run {
        block.push_str(&format!("\n{run}"));
    }
    if let Some(commit) = commit
        && !commit.is_empty()
        && commit.len() <= 64
        && commit.chars().all(|c| c.is_ascii_hexdigit())
    {
        block.push_str(&format!("\nTested {commit}"));
    }
    let more = |n| {
        format!(
            "\n\n{n} more on origin/test-history. See incidents.json and nights/{night}/{{facts,list}}.json"
        )
    };
    let end = "\n```";
    let budget = remaining - size(&more(items.len())) - size(end);
    let mut skipped = 0;
    let mut previous = None;
    for item in items {
        // A time complaint can name the same long test as the timeout immediately above it.
        let mut detail = item.detail.replace("```", "\\u0060\\u0060\\u0060");
        if item.kind == Kind::Review
            && let Some((test, _)) = detail.rsplit_once(" takes ")
            && block.lines().any(|line| line == test)
        {
            detail = format!("Short list. {}", item.line);
        }
        let gap = if item.kind == Kind::Incomplete && previous == Some(item.kind) {
            "\n"
        } else {
            "\n\n"
        };
        let room = budget.saturating_sub(size(&block) + size(gap));
        match fitting(detail, room) {
            Some(detail) => {
                block.push_str(gap);
                block.push_str(&detail);
                previous = Some(item.kind);
            }
            None => skipped += 1,
        }
    }
    if skipped > 0 {
        block.push_str(&more(skipped));
    }
    block.push_str(end);
    block
}

/// The detail within `room`. One merge can break more tests than the message holds, so the cause and the
/// command that repeats them stay, with the tests that fit in between.
fn fitting(detail: String, room: usize) -> Option<String> {
    if size(&detail) <= room {
        return Some(detail);
    }
    let lines: Vec<&str> = detail.lines().collect();
    let [cause, tests @ .., command] = &lines[..] else {
        return None;
    };
    (0..tests.len()).rev().find_map(|kept| {
        let mut short = vec![*cause];
        short.extend(&tests[..kept]);
        let left = tests.len() - kept;
        let note = format!("{left} more lines in incidents.json on origin/test-history");
        short.extend([note.as_str(), *command]);
        let short = short.join("\n");
        (size(&short) <= room).then_some(short)
    })
}

fn size(text: &str) -> usize {
    text.encode_utf16().count()
}

fn display(text: &str) -> Value {
    json!({"type": 10, "content": text})
}

fn label(section: Section) -> &'static str {
    match section {
        Section::Kotlin => "Kotlin tests",
        Section::Panel => "Panel tests",
        Section::Rust => "Rust tests",
        Section::JourneysBrowser => "Browser tests",
        Section::JourneysGame => "Game tests",
        Section::Desktop => "Desktop app",
        Section::Scale => "Realm scale tests",
        Section::Full => "Full deployment",
    }
}

// A Gradle module distinguishes two Kotlin failures without showing a class path or a test name.
fn module(test: &str) -> Option<String> {
    let (name, _) = test.strip_prefix(':')?.split_once(' ')?;
    if name.is_empty()
        || name.len() > 22
        || !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
    {
        return None;
    }
    let mut name = name.to_owned();
    name[..1].make_ascii_uppercase();
    Some(name)
}

fn subject(item: &Incident) -> String {
    match item
        .sightings
        .first()
        .and_then(|seen| module(&seen.test.unit))
    {
        Some(part) if item.section == Section::Kotlin => format!("{part} (Kotlin)"),
        _ => label(item.section).to_owned(),
    }
}

fn timed_out(seen: &Sighting) -> bool {
    let message = seen.message.to_ascii_lowercase();
    !seen.own_check
        && (message.contains("timed out")
            || message.contains("timeoutexception")
            || message.contains("after waiting for")
                && message.contains("did not run to completion"))
}

fn failure(item: &Incident) -> Finding {
    let kind = if !item.sightings.is_empty() && item.sightings.iter().all(timed_out) {
        Kind::Timeout
    } else if item.cause == Cause::Sometimes {
        Kind::Intermittent
    } else {
        Kind::Failed
    };
    let mut line = subject(item);
    let mut detail = format!("{} ({})", kind.title(), item.section.name());
    if let Some(merge) = &item.merge {
        line.push_str(&format!(" after {merge}"));
        detail.push_str(&format!(" after {merge} ({})", merge.commit));
    }
    if let Some((failed, runs)) = item.runs {
        line.push_str(&format!(" in {failed} of {runs} runs"));
        detail.push_str(&format!(" ({failed} of {runs})"));
    }
    for suspect in &item.suspects {
        detail.push_str(&format!("\nPossible cause: {suspect} ({})", suspect.commit));
    }
    for seen in &item.sightings {
        detail.push_str(&format!("\n{}", seen.test));
    }
    match item.section {
        Section::Full => detail.push_str("\nCheck the deployment on GitHub only."),
        Section::Rust | Section::Scale => detail.push_str("\ncargo xtask ready"),
        Section::Kotlin | Section::Panel
            if !item
                .sightings
                .iter()
                .any(|s| item.section.repeats(&s.test) || is_only_of_the_night(&s.test)) =>
        {
            detail.push_str("\ncargo xtask ready")
        }
        _ => detail.push_str(&format!("\ncargo xtask test --night {}", item.id)),
    }
    Finding { kind, line, detail }
}

fn review(complaint: &str) -> String {
    if let Some((test, times)) = complaint.rsplit_once(" takes ")
        && let Some(times) = times.strip_suffix(" s a core test may take")
        && let Some((took, limit)) = times.split_once(" s, more than the ")
        && [took, limit]
            .iter()
            .all(|s| s.len() <= 10 && s.chars().all(|c| c.is_ascii_digit() || c == '.'))
    {
        let name =
            module(test).map_or_else(|| "Core test".to_owned(), |part| format!("{part} test"));
        return format!("{name} took {took} s. Limit {limit} s.");
    }
    if complaint.starts_with("nothing ran") {
        "A required test is missing.".to_owned()
    } else {
        "Check the time budget for core tests.".to_owned()
    }
}

#[cfg(test)]
mod tests {
    use crate::cluster::report::steps_in;
    use std::collections::BTreeSet;

    use jiff::civil::date;

    use super::*;
    use crate::night::history::Facts;
    use crate::night::incident::{Fixed, KEPT_SOURCES, Merge, step_test};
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

    const RUN: &str = "https://github.com/owner/repo/actions/runs/42";

    fn said(incidents: &[Incident]) -> Option<Value> {
        let tonight = Sections::from([(
            Section::Kotlin,
            Facts {
                commit: "abcdef".into(),
                ..Facts::default()
            },
        )]);
        message(
            NIGHT,
            &tonight,
            &Sections::new(),
            incidents,
            &ListChange::default(),
            Some(RUN),
        )
    }

    fn displays(value: &Value) -> Vec<&str> {
        let mut texts = Vec::new();
        if let Some(text) = value["content"].as_str() {
            texts.push(text);
        }
        if let Some(children) = value["components"].as_array() {
            for child in children {
                texts.extend(displays(child));
            }
        }
        texts
    }

    #[test]
    fn a_good_night_says_nothing() {
        let mut old = incident(Cause::Mistake);
        old.found = date(2026, 12, 29);
        assert_eq!(said(&[]), None);
        assert_eq!(said(&[old, incident(Cause::Fix)]), None);
    }

    #[test]
    fn a_break_comes_first_and_the_copy_has_every_test_and_the_merge() {
        let mut timeout = incident(Cause::Sometimes);
        timeout.merge = None;
        timeout.runs = Some((1, 3));
        timeout.sightings[0].own_check = false;
        timeout.sightings[0].message =
            "UncompletedCoroutinesError: After waiting for 1m, the test body did not run to completion".into();
        let mut broken = incident(Cause::Mistake);
        broken.id = "2026-12-30/2".into();
        let mut other = broken.sightings[0].clone();
        other.test.name = "another test".into();
        broken.sightings.push(other);
        let message = said(&[timeout, broken]).unwrap();
        let text = displays(&message).join("\n");
        let (summary, copy) = text.split_once("```").unwrap();
        assert!(summary.find("#731").unwrap() < summary.find("Timed out").unwrap());
        assert!(summary.contains("1 of 3"));
        assert!(summary.contains(RUN) && copy.contains(RUN));
        assert!(!summary.contains("a page has one owner"));
        assert!(copy.contains(":realm a.OwnersTest > a page has one owner"));
        assert!(copy.contains(":realm a.OwnersTest > another test"));
        assert!(copy.contains("#731 (abc)") && copy.contains("abcdef"));
        assert!(copy.contains("cargo xtask test --night 2026-12-30/2\n"));
    }

    #[test]
    fn a_merge_that_breaks_more_tests_than_fit_keeps_its_cause_and_command() {
        let mut broken = incident(Cause::Mistake);
        let seen = broken.sightings[0].clone();
        broken.sightings = (1..=60)
            .map(|i| {
                let mut seen = seen.clone();
                seen.test.name = format!("case {i} {}", "keeps it whole ".repeat(10));
                seen
            })
            .collect();
        let message = said(&[broken]).unwrap();
        let texts = displays(&message);
        assert!(texts.iter().map(|it| size(it)).sum::<usize>() <= LIMIT);
        let copy = texts.last().unwrap();
        assert!(copy.contains("#731 (abc)") && copy.contains("case 1 "));
        assert!(!copy.contains("case 60 ") && copy.contains("more lines in incidents.json"));
        assert!(copy.contains("cargo xtask test --night 2026-12-30/1\n"));
    }

    #[test]
    fn a_step_only_the_night_runs_is_repeated_by_the_nights_command() {
        // `ready` never runs it, so it would say that all is well.
        let command = |step: &str| {
            let mut found = incident(Cause::Unexplained);
            found.section = Section::Panel;
            found.sightings[0].test = step_test(step);
            failure(&found).detail
        };
        assert!(command(KEPT_SOURCES).ends_with("cargo xtask test --night 2026-12-30/1"));
        assert!(command("panel:analyze").ends_with("cargo xtask ready"));
    }

    #[test]
    fn a_repair_needs_no_work() {
        let mut fixed = incident(Cause::Mistake);
        fixed.found = date(2026, 12, 29);
        fixed.id = "2026-12-29/1".to_owned();
        fixed.fixed = Some(Fixed {
            on: NIGHT,
            edited: BTreeSet::new(),
        });
        let message = said(&[fixed]).unwrap();
        let text = displays(&message).join("\n");
        assert!(text.contains("fixed"));
        assert!(!text.contains("--night"));
    }

    #[test]
    fn the_count_includes_incomplete_checks_missing_results_and_the_short_list() {
        let mut game = Facts {
            trouble: Some("oldest-paper: no report in /home/runner/work".into()),
            ..Facts::default()
        };
        game.units
            .entry("game".into())
            .or_default()
            .tests
            .insert("jump".into(), Default::default());
        let tonight = Sections::from([(Section::JourneysGame, game)]);
        let before = Sections::from([(Section::Desktop, Facts::default())]);
        let mut list = ListChange::default();
        list.complaints
            .push("test takes 23.3 s, more than the 5 s a core test may take".into());
        let message = message(
            NIGHT,
            &tonight,
            &before,
            &[incident(Cause::Unexplained)],
            &list,
            Some(RUN),
        )
        .unwrap();
        let text = displays(&message).join("\n");
        assert!(text.lines().next().unwrap().contains('4'), "{text}");
        assert!(text.contains("oldest Paper") && text.contains("1 game test passed"));
        assert!(text.contains("Desktop app") && text.contains("23.3 s"));
        assert!(!text.contains("/home/runner"));
    }

    #[test]
    fn a_stopped_deployment_says_at_which_stage() {
        let full = Facts {
            trouble: Some(format!("it stopped while {}, and", Stage::Release.says())),
            cluster: Some(Report {
                steps: steps_in("✖ Running ci:flux in 9s (failed)"),
                ..Report::default()
            }),
            ..Facts::default()
        };
        let message = message(
            NIGHT,
            &Sections::from([(Section::Full, full)]),
            &Sections::new(),
            &[],
            &ListChange::default(),
            Some(RUN),
        )
        .unwrap();
        let text = displays(&message).join("\n");
        let stopped = format!("{}, in ci:flux.", Stage::Release.says());
        assert!(text.contains(&stopped), "{text}");
    }

    #[test]
    fn even_hostile_names_stay_in_one_block_and_every_test_shown_has_its_command() {
        let many: Vec<_> = (1..=30)
            .map(|i| {
                let mut item = incident(Cause::Mistake);
                item.id = format!("{NIGHT}/{i}");
                item.sightings[0].test.name = format!(
                    "case {i} @everyone\n``` **<@123>** {}",
                    "𐀀".repeat(if i == 1 { 5000 } else { 70 })
                );
                item
            })
            .collect();
        let message = said(&many).unwrap();
        assert_eq!(message["allowed_mentions"], json!({"parse": []}));
        assert_eq!(message["flags"], 1 << 15);
        let parts = displays(&message);
        assert!(
            parts
                .iter()
                .map(|s| s.encode_utf16().count())
                .sum::<usize>()
                <= 4000
        );
        let text = parts.join("\n");
        let [summary, copy, _] = text.split("```").collect::<Vec<_>>()[..] else {
            panic!("expected exactly one code block");
        };
        assert!(!summary.contains("@everyone"));
        assert!(summary.lines().next().unwrap().contains("30"));
        assert_eq!(summary.matches("#731").count(), 30);
        assert!(copy.contains("test-history"));
        assert!(copy.contains("case 1 ") && copy.contains("case 2 "));
        let commands: Vec<_> = copy
            .lines()
            .filter(|line| line.starts_with("cargo"))
            .collect();
        assert!(copy.contains(&format!("{} more", 30 - commands.len())));
        for item in many {
            let (_, number) = item.id.split_once('/').unwrap();
            let command = format!("cargo xtask test --night {}", item.id);
            assert!(
                !copy.contains(&format!("case {number} "))
                    || copy.lines().any(|line| line == command)
            );
        }
    }
}
