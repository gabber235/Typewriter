use super::*;
use crate::short_list::TestId;
use crate::test_support::{TempRoot, refusal};

fn paths(paths: &[&str]) -> Vec<PathBuf> {
    paths.iter().map(PathBuf::from).collect()
}

#[test]
fn a_change_runs_the_parts_it_touches_and_the_journeys_through_them() {
    use Share::{Components, Fast, JourneysBrowser, JourneysGame, Kotlin, Panel, Rust};
    let affected = |changed: &[&str]| Share::affected(&paths(changed));
    assert_eq!(
        affected(&["panel/lib/a.dart"]),
        [Panel, Fast, JourneysBrowser]
    );
    assert_eq!(
        affected(&["services/sdk/a.kt"]),
        [Kotlin, Fast, JourneysBrowser, JourneysGame]
    );
    assert_eq!(
        affected(&["backend/access/a.rs"]),
        [Rust, Components, Fast, JourneysBrowser, JourneysGame]
    );
    assert_eq!(affected(&["documentation/src/a.md"]), [Fast]);
    assert!(affected(&["AGENTS.md"]).is_empty());
    assert_eq!(affected(&["xtask/src/main.rs"]), [Fast]);
    assert_eq!(
        affected(&["skir-src/a.skir"]),
        Share::value_variants(),
        "the protocol is in all of them"
    );
}

/// A repository on `features/v1` with one listed test of the panel, and a branch that adds another.
fn change() -> TempRoot {
    let root = TempRoot::new();
    root.git(&["init", "--quiet", "--initial-branch=features/v1"]);
    root.write(
        "harness/test-rules.toml",
        include_str!("../../../harness/test-rules.toml"),
    );
    root.write("panel/test/listed_test.dart", "");
    root.write("panel/test/other_test.dart", "");
    root.write(
        "harness/short-list.toml",
        "[[panel]]\nunit = \"panel/test/gone_test.dart\"\nmillis = 1\nrule = \"breadth\"\nwhy = \"w\"\nsince = \"2026-12-30\"\n\
         [[panel]]\nunit = \"panel/test/listed_test.dart\"\nmillis = 1\nrule = \"breadth\"\nwhy = \"w\"\nsince = \"2026-12-30\"\n",
    );
    root.git(&["add", "."]);
    root.commit("feat: start");
    root.git(&["update-ref", "refs/remotes/origin/features/v1", "HEAD"]);
    root.git(&["checkout", "--quiet", "-b", "feat/it"]);
    root
}

#[test]
fn new_and_edited_tests_run_apart_from_the_list_and_what_is_gone_does_not() {
    let root = change();
    root.write("panel/test/new_test.dart", "");
    let selection = Selection::of(&root.ctx, Part::Panel).unwrap();
    assert_eq!(
        selection.edited,
        BTreeSet::from(["panel/test/new_test.dart".to_owned()])
    );
    assert!(selection.listed.contains("panel/test/listed_test.dart"));
    assert!(!selection.listed.contains("panel/test/gone_test.dart"));

    root.write("panel/test/listed_test.dart", "// edited");
    let selection = Selection::of(&root.ctx, Part::Panel).unwrap();
    assert!(selection.edited.contains("panel/test/listed_test.dart"));
    assert!(!selection.listed.contains("panel/test/listed_test.dart"));
}

/// Another worktree with the same files takes over the result of the list, and knows nothing of a failure
/// here.
#[test]
fn a_listed_test_that_failed_here_stays_in_the_list() {
    let root = change();
    let unit = "panel/test/listed_test.dart".to_owned();
    let test = TestId {
        unit: unit.clone(),
        name: "opens".to_owned(),
    };
    open_failures::open(&root.ctx, Part::Panel, &BTreeSet::from([test])).unwrap();
    let selection = Selection::of(&root.ctx, Part::Panel).unwrap();
    assert!(selection.edited.contains(&unit) && selection.listed.contains(&unit));
}

#[test]
fn the_kotlin_steps_bring_the_panels_fixtures_up_to_date_only_for_the_test_that_reads_them() {
    let root = change();
    root.write(
        "services/settings.gradle.kts",
        "includeProject(\"realm\", \"runtime/realm\")\n",
    );
    let edit = |suite: &str| {
        root.write(
            &format!("services/runtime/realm/src/test/kotlin/{suite}.kt"),
            &format!("package com.typewritermc.realm.edit\n\nval {suite} by testSuite {{}}\n"),
        );
    };
    let readers = || -> Vec<&str> {
        graph::before(&[Area::Services])
            .into_iter()
            .filter(|step| {
                let sources = step.sources(&root.ctx).unwrap();
                sources.contains(&"creation-fixtures")
            })
            .map(|step| step.name)
            .collect()
    };
    edit("FieldEditTest");
    assert!(readers().is_empty());
    // It runs again because it failed here, which is no part of what a result is kept for: its pass
    // would otherwise change what the step reads while it runs.
    let failed = TestId {
        unit: ":realm com.typewritermc.realm.edit.PanelCreationCommitTest".to_owned(),
        name: "commits".to_owned(),
    };
    open_failures::open(&root.ctx, Part::Kotlin, &BTreeSet::from([failed.clone()])).unwrap();
    let selection = Selection::of(&root.ctx, Part::Kotlin).unwrap();
    assert!(selection.edited.contains(&failed.unit));
    assert!(readers().is_empty());
    edit("PanelCreationCommitTest");
    assert_eq!(readers(), ["kotlin:edited"]);
}

/// The list runs at least what a person named, also before the first night wrote one.
#[test]
fn core_tests_run_whether_or_not_a_night_listed_them() {
    let root = change();
    let listed = Selection::of(&root.ctx, Part::Panel).unwrap().listed;
    let rules = TestRules::load(&root.ctx).unwrap();
    for core in rules.core_tests(Part::Panel) {
        assert!(listed.contains(&core.unit), "{core}");
    }
}

#[test]
fn the_verdict_names_the_first_thing_to_fix_and_what_comes_after() {
    let steps = graph::before(&[Area::Panel]);
    assert!(verdict(&steps, &[], 61).is_ok());
    let failed = |step, why: &str| Failed {
        step,
        why: why.to_owned(),
        log: Some(PathBuf::from("/logs/a.log")),
    };
    let text = refusal(verdict(
        &steps,
        &[
            failed("panel:edited", "a_test.dart > opens\n    expected 1"),
            failed("quality", "a rule"),
        ],
        61,
    ));
    assert_eq!(
        text,
        "NOT READY. Fix this first: panel:edited\n  a_test.dart > opens\n    expected 1\n  \
         full log: /logs/a.log\nAfter that: quality"
    );
}

#[test]
fn a_journey_file_names_the_requirements_it_proves() {
    let kotlin = "requirement(\"GAME-E1\", \"events\") {}\nrequirement(\n    \"GAME-E9\",\n    \"more\",\n) {}\n";
    assert_eq!(requirements(kotlin), ["GAME-E1", "GAME-E9"]);
    assert_eq!(
        requirements("scenario(\"PAGE-1.E2\", \"it\", (a) {});\nscenario(\"no id\", 1);"),
        ["PAGE-1.E2"]
    );
    assert!(tells_journeys(
        Suite::PanelWeb,
        Path::new("panel/integration_test/pages_test.dart")
    ));
    assert!(!tells_journeys(
        Suite::Game,
        Path::new("services/playtest/src/gameTest/kotlin/A.kt")
    ));
}
