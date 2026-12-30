//! Tests of what CI's workflows decide outside xtask, before a job has it built.

use std::fs;
use std::path::Path;
use std::process::{Command, Output};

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

/// What `.github/actions/devenv/builds-stack.sh` answers: whether jobs of their own build the
/// stack's Rust, in a ready pull request with suites whose plan holds the checks `jobs`.
fn builds_stack_apart(jobs: &[&str], has_sccache: bool, has_finished_builds: bool) -> bool {
    let jobs: Vec<_> = jobs
        .iter()
        .map(|job| serde_json::json!({ "job": job, "areas": [job] }))
        .collect();
    builds_stack(&[
        ("RUNS_SUITES", "true"),
        ("SUITES", r#"[{"name":"game"}]"#),
        ("JOBS", &serde_json::json!(jobs).to_string()),
        ("HAS_SCCACHE", &has_sccache.to_string()),
        ("HAS_FINISHED_BUILDS", &has_finished_builds.to_string()),
    ])
}

fn builds_stack(env: &[(&str, &str)]) -> bool {
    answer("builds-stack.sh", env)
}

/// What a script of the devenv action that decides something prints.
fn answer(script: &str, env: &[(&str, &str)]) -> bool {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    let output = Command::new("bash")
        .arg(root.join(".github/actions/devenv").join(script))
        .envs(env.iter().copied())
        .output()
        .unwrap();
    assert!(output.status.success(), "{output:?}");
    match String::from_utf8(output.stdout).unwrap().trim() {
        "true" => true,
        "false" => false,
        other => panic!("not an answer: {other}"),
    }
}

/// A suite that builds the stack's Rust beside its Gradle build runs into its step limit.
#[test]
fn the_stack_is_built_apart_unless_the_suites_find_it_finished() {
    assert!(!builds_stack_apart(&["services", "panel"], true, true));

    assert!(builds_stack_apart(&["services", "components"], true, true));
    assert!(builds_stack_apart(&["services"], true, false));
    assert!(builds_stack_apart(&["services"], false, true));
}

#[test]
fn no_stack_is_built_apart_for_a_run_without_suites() {
    for (runs, suites) in [("false", r#"[{"name":"game"}]"#), ("true", "[]")] {
        assert!(!builds_stack(&[
            ("RUNS_SUITES", runs),
            ("SUITES", suites),
            ("JOBS", r#"[{"job":"components"}]"#),
            ("HAS_SCCACHE", "false"),
            ("HAS_FINISHED_BUILDS", "false"),
        ]));
    }
}

/// What `.github/actions/devenv/generates-apart.sh` answers for a run that plans these jobs and
/// suites, each given by its caches.
fn generates_apart(seeds: bool, runs_suites: bool, jobs: &[&str], suites: &[&str]) -> bool {
    let rows = |caches: &[&str]| {
        let rows: Vec<_> = caches
            .iter()
            .map(|caches| serde_json::json!({ "caches": caches }))
            .collect();
        serde_json::json!(rows).to_string()
    };
    answer(
        "generates-apart.sh",
        &[
            ("SEEDS", &seeds.to_string()),
            ("RUNS_SUITES", &runs_suites.to_string()),
            ("JOBS", &rows(jobs)),
            ("SUITES", &rows(suites)),
        ],
    )
}

const GENERATES: &str = "gradle flutter gradle-outputs";

#[test]
fn sources_are_generated_apart_when_more_than_one_job_reads_them() {
    assert!(generates_apart(false, false, &[GENERATES, GENERATES], &[]));
    assert!(generates_apart(false, true, &[GENERATES, ""], &[GENERATES]));

    assert!(!generates_apart(
        false,
        true,
        &["", "sccache"],
        &["sccache"]
    ));
    assert!(!generates_apart(
        false,
        true,
        &[GENERATES, ""],
        &["sccache"]
    ));
    // A draft pull request plans its suites and starts none.
    assert!(!generates_apart(false, false, &[GENERATES], &[GENERATES]));
}

/// The services job saves the compiled builders, which a job that restores its sources never has.
#[test]
fn a_seeding_run_generates_in_the_job_that_saves_the_caches() {
    assert!(!generates_apart(true, false, &[GENERATES, GENERATES], &[]));
}

fn devenv_package(checkout: &Path) -> Output {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    Command::new("bash")
        .arg(root.join(".github/actions/devenv/devenv-package.sh"))
        .current_dir(checkout)
        .output()
        .unwrap()
}

const LOCKED_REV: &str = "674a2028661e550a97400c1cc992b9cca9a668a1";

/// A lock whose root takes `nixpkgs` from the node `nixpkgs_2`, beside another input's `nixpkgs`.
fn devenv_lock() -> serde_json::Value {
    let node = |rev: &str| {
        serde_json::json!({
            "locked": { "type": "github", "owner": "NixOS", "repo": "nixpkgs", "rev": rev },
            "original": { "type": "github", "owner": "NixOS", "repo": "nixpkgs", "ref": "nixpkgs-unstable" },
        })
    };
    serde_json::json!({
        "nodes": {
            "nixpkgs": node("c6886d43ba48ee635b6fdd0959ce725b4d72efd2"),
            "nixpkgs_2": node(LOCKED_REV),
            "root": { "inputs": { "nixpkgs": "nixpkgs_2" } },
        },
        "root": "root",
        "version": 7,
    })
}

/// CI once installed the newest devenv, so a nixpkgs that could not build it failed every run.
#[test]
fn ci_installs_devenv_from_the_nixpkgs_the_shell_is_locked_to() {
    let checkout = tempfile::tempdir().unwrap();
    fs::write(
        checkout.path().join("devenv.lock"),
        devenv_lock().to_string(),
    )
    .unwrap();

    let output = devenv_package(checkout.path());
    assert!(output.status.success(), "{output:?}");
    assert_eq!(
        String::from_utf8(output.stdout).unwrap().trim(),
        format!("github:NixOS/nixpkgs/{LOCKED_REV}#devenv")
    );
}

#[test]
fn a_lock_that_pins_no_nixpkgs_commit_names_no_devenv() {
    let changed = |change: fn(&mut serde_json::Value)| {
        let mut lock = devenv_lock();
        change(&mut lock);
        Some(lock.to_string())
    };
    let locks = [
        ("missing", None),
        ("empty", Some(String::new())),
        ("not JSON", Some("<<<<<<< HEAD".to_owned())),
        (
            "without the input",
            changed(|lock| lock["nodes"]["root"]["inputs"] = serde_json::json!({})),
        ),
        (
            "without its node",
            changed(|lock| lock["nodes"]["root"]["inputs"]["nixpkgs"] = "gone".into()),
        ),
        (
            "without an owner",
            changed(|lock| lock["nodes"]["nixpkgs_2"]["locked"]["owner"] = serde_json::Value::Null),
        ),
        (
            "with an empty repository",
            changed(|lock| lock["nodes"]["nixpkgs_2"]["locked"]["repo"] = "".into()),
        ),
        (
            "without a commit",
            changed(|lock| lock["nodes"]["nixpkgs_2"]["locked"]["rev"] = serde_json::Value::Null),
        ),
        (
            "with an empty commit",
            changed(|lock| lock["nodes"]["nixpkgs_2"]["locked"]["rev"] = "".into()),
        ),
        (
            "with a branch",
            changed(|lock| lock["nodes"]["nixpkgs_2"]["locked"]["rev"] = "nixpkgs-unstable".into()),
        ),
    ];
    for (name, lock) in locks {
        let checkout = tempfile::tempdir().unwrap();
        if let Some(lock) = lock {
            fs::write(checkout.path().join("devenv.lock"), lock).unwrap();
        }
        let output = devenv_package(checkout.path());
        assert_eq!(output.status.code(), Some(1), "{name}: {output:?}");
        assert!(output.stdout.is_empty(), "{name}: {output:?}");
        let error = String::from_utf8(output.stderr).unwrap();
        assert!(
            error.contains("::error::devenv.lock pins no nixpkgs commit"),
            "{name}: {error}"
        );
    }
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
