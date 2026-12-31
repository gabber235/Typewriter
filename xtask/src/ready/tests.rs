use super::*;
use crate::proof::Inputs;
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

/// [`change`] with three more listed tests, two of which ran `panel/lib/a.dart` and `panel/lib/b.dart` at
/// night and one that no night has seen. Its context chooses by that night.
fn recorded() -> (TempRoot, Context) {
    let root = change();
    let mut list = String::new();
    for name in ["a", "b", "new"] {
        root.write(&format!("panel/test/{name}_test.dart"), "");
        root.write(&format!("panel/lib/{name}.dart"), "");
        list.push_str(&format!(
            "[[panel]]\nunit = \"panel/test/{name}_test.dart\"\nmillis = 1\nrule = \"breadth\"\n\
             why = \"w\"\nsince = \"2026-12-30\"\n"
        ));
    }
    root.write("harness/short-list.toml", &list);
    root.write("panel/pubspec.yaml", "");
    root.write("services/runtime/realm/src/main/kotlin/A.kt", "");
    root.write("backend/access/a.rs", "");
    root.git(&["add", "."]);
    root.commit("feat: list");
    root.git(&["update-ref", "refs/remotes/origin/features/v1", "HEAD"]);
    let night = root.record_night(&[
        ("panel/test/a_test.dart", &["panel/lib/a.dart"]),
        ("panel/test/b_test.dart", &["panel/lib/b.dart"]),
        (":realm A", &["services/runtime/realm/src/main/kotlin/A.kt"]),
    ]);
    let ctx = root.ctx.choosing_by(Some(night));
    (root, ctx)
}

/// The listed units of the panel that no person named, by the name of their file.
fn chosen(ctx: &Context) -> Vec<String> {
    let core = TestRules::load(ctx).unwrap();
    let core: BTreeSet<&str> = core
        .core_tests(Part::Panel)
        .iter()
        .map(|test| test.unit.as_str())
        .collect();
    let listed = Selection::of(ctx, Part::Panel).unwrap().listed;
    assert!(core.iter().all(|unit| listed.contains(*unit)), "the core");
    listed
        .iter()
        .filter(|unit| !core.contains(unit.as_str()))
        .map(|unit| {
            let name = unit.strip_prefix("panel/test/").unwrap();
            name.strip_suffix("_test.dart").unwrap().to_owned()
        })
        .collect()
}

#[test]
fn of_the_list_only_what_ran_the_changed_code_runs_and_what_no_night_saw() {
    let (root, ctx) = recorded();
    root.write("panel/lib/a.dart", "edit");
    assert_eq!(chosen(&ctx), ["a", "new"]);

    // A test runs by itself, and the harness, CI, documents and other parts have checks of their own.
    for elsewhere in [
        "panel/test/more_test.dart",
        "panel/README.md",
        "backend/access/a.rs",
        "services/runtime/realm/src/main/kotlin/A.kt",
        "xtask/src/graph.rs",
        ".github/workflows/ci.yml",
    ] {
        root.write(elsewhere, "edit");
    }
    assert_eq!(chosen(&ctx), ["a", "new"]);

    root.git(&["mv", "panel/lib/b.dart", "panel/lib/moved.dart"]);
    assert_eq!(chosen(&ctx), ["a", "b", "new"], "by its old name");
}

#[test]
fn code_without_lines_counts_through_what_the_change_touches_beside_it() {
    let (root, ctx) = recorded();
    root.write("panel/lib/unseen.dart", "new");
    let alone = Selection::of(&ctx, Part::Panel).unwrap();
    assert_eq!(
        chosen(&ctx),
        ["a", "b", "new"],
        "nothing says what it reaches"
    );
    assert!(
        alone.said.contains("panel/lib/unseen.dart"),
        "{}",
        alone.said
    );

    root.write("panel/lib/a.dart", "edit");
    let beside = Selection::of(&ctx, Part::Panel).unwrap();
    assert_eq!(chosen(&ctx), ["a", "new"]);
    assert!(
        beside.said.contains("panel/lib/unseen.dart"),
        "{}",
        beside.said
    );
}

#[test]
fn the_whole_list_runs_for_what_is_no_code_but_changes_how_the_code_behaves() {
    for cause in [
        "panel/pubspec.yaml",
        "panel/assets/icon.svg",
        "skir-src/editor/v1/a.skir",
        "services/protocol/generate.ts",
        "devenv.nix",
        "harness/quarantine.toml",
    ] {
        let (root, ctx) = recorded();
        root.write("panel/lib/a.dart", "edit");
        root.write(cause, "edit");
        assert_eq!(chosen(&ctx), ["a", "b", "new"], "{cause}");
        let said = Selection::of(&ctx, Part::Panel).unwrap().said;
        assert!(said.contains(cause), "{said}");
    }
    assert!(is_code(
        Part::Kotlin,
        "services/runtime/realm/src/main/kotlin/A.kt"
    ));
    assert!(!is_code(
        Part::Kotlin,
        "services/build-logic/src/main/kotlin/A.kt"
    ));
}

#[test]
fn the_whole_list_runs_without_a_night_as_on_github() {
    let (root, ctx) = recorded();
    root.write("panel/lib/a.dart", "edit");
    assert_eq!(chosen(&ctx.choosing_by(None)), ["a", "b", "new"]);
}

#[test]
fn a_result_of_some_of_the_list_never_counts_for_others_of_it() {
    let (root, some) = recorded();
    root.write("panel/lib/a.dart", "edit");
    let step = |name| graph::CHECKS.iter().find(|it| it.name == name).unwrap();
    let fingerprint = |ctx: &Context, name| Inputs::of(ctx, step(name)).unwrap().fingerprint();
    let whole = some.choosing_by(None);
    assert_ne!(
        fingerprint(&some, "panel:short-list"),
        fingerprint(&whole, "panel:short-list")
    );
    assert_eq!(
        fingerprint(&some, "panel:analyze"),
        fingerprint(&whole, "panel:analyze"),
        "it runs no listed test"
    );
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
