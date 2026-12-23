//! Tests of what CI's workflows decide outside xtask, before a job has it built.

use std::fs;
use std::path::Path;
use std::process::Command;

/// What `.github/actions/devenv/cache-policy.sh` answers for a run: whether its jobs save the tool
/// caches.
fn saves_caches(event: &str, git_ref: &str, seeds: bool) -> bool {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    let output = Command::new("bash")
        .arg(root.join(".github/actions/devenv/cache-policy.sh"))
        .env("EVENT", event)
        .env("REF", git_ref)
        .env("SEEDS_CACHES", seeds.to_string())
        .output()
        .unwrap();
    assert!(output.status.success(), "{output:?}");
    match String::from_utf8(output.stdout).unwrap().trim() {
        "true" => true,
        "false" => false,
        other => panic!("not an answer: {other}"),
    }
}

/// Every entry shares the repository's 10 GB and GitHub evicts the least recently used, whichever
/// branch it belongs to, so one pull request's saves evict what every other one restores.
#[test]
fn only_a_seeding_job_of_the_default_branch_saves_the_tool_caches() {
    let saves = |event, git_ref| saves_caches(event, git_ref, true);
    assert!(!saves("pull_request", "refs/pull/629/merge"));
    assert!(!saves("push", "refs/heads/features/v1"));
    assert!(!saves("workflow_dispatch", "refs/heads/feat/topic"));
    // These run beside a pull request's code with the default branch as their ref.
    assert!(!saves("pull_request_target", "refs/heads/develop"));
    assert!(!saves("workflow_run", "refs/heads/develop"));
    // The nightly suites run on the default branch too.
    assert!(!saves_caches("schedule", "refs/heads/develop", false));

    assert!(saves("push", "refs/heads/develop"));
    assert!(saves("schedule", "refs/heads/develop"));
    assert!(saves("workflow_dispatch", "refs/heads/develop"));
}

const PANEL_BUILDERS: [&str; 2] = [
    "panel/.dart_tool/build/entrypoint",
    "panel/testkit/.dart_tool/build/entrypoint",
];

fn panel_builders(root: &Path, action: &str) -> bool {
    let script = Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .join(".github/actions/devenv/panel-builders.sh");
    Command::new("bash")
        .arg(script)
        .arg(action)
        .current_dir(root)
        .output()
        .unwrap()
        .status
        .success()
}

fn compiled_panel_builders() -> tempfile::TempDir {
    let root = tempfile::tempdir().unwrap();
    for directory in PANEL_BUILDERS {
        let directory = root.path().join(directory);
        fs::create_dir_all(&directory).unwrap();
        for file in [
            "build.dart",
            "build.dart.aot",
            "build.dart.aot.deps",
            "build.dart.aot.digest",
            "build.dart.aot.digest.stamp",
        ] {
            fs::write(directory.join(file), file).unwrap();
        }
    }
    root
}

fn kept_panel_builders(root: &Path) -> usize {
    PANEL_BUILDERS
        .iter()
        .filter(|directory| root.join(directory).exists())
        .count()
}

#[test]
fn restored_panel_builders_stay_only_as_they_were_sealed() {
    let root = compiled_panel_builders();
    assert!(panel_builders(root.path(), "seal"));
    assert!(panel_builders(root.path(), "check"));
    assert_eq!(kept_panel_builders(root.path()), 2);

    for damage in [
        |file: &Path| fs::write(file, "damaged").unwrap(),
        |file: &Path| fs::remove_file(file).unwrap(),
    ] {
        for directory in PANEL_BUILDERS {
            let root = compiled_panel_builders();
            assert!(panel_builders(root.path(), "seal"));
            damage(&root.path().join(directory).join("build.dart.aot"));
            assert!(panel_builders(root.path(), "check"));
            assert_eq!(kept_panel_builders(root.path()), 0);
        }
    }
}

#[test]
fn panel_builders_sealed_in_another_checkout_are_never_reused() {
    let sealed = compiled_panel_builders();
    assert!(panel_builders(sealed.path(), "seal"));
    let elsewhere = tempfile::tempdir().unwrap();
    let moved = elsewhere.path().join("checkout");
    fs::rename(sealed.path(), &moved).unwrap();

    assert!(panel_builders(&moved, "check"));
    assert_eq!(kept_panel_builders(&moved), 0);
}

#[test]
fn unsealed_or_missing_panel_builders_leave_a_clean_build() {
    let unsealed = compiled_panel_builders();
    assert!(panel_builders(unsealed.path(), "check"));
    assert_eq!(kept_panel_builders(unsealed.path()), 0);

    let missing = tempfile::tempdir().unwrap();
    assert!(panel_builders(missing.path(), "check"));
}

#[test]
fn an_incomplete_compile_is_never_sealed() {
    let root = compiled_panel_builders();
    fs::remove_file(
        root.path()
            .join(PANEL_BUILDERS[1])
            .join("build.dart.aot.digest"),
    )
    .unwrap();
    assert!(!panel_builders(root.path(), "seal"));
}
