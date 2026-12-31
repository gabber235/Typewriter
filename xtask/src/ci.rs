//! Tests of what CI's workflows decide outside xtask, before a job has it built.

use std::fs;
use std::io::Write as _;
use std::net::{TcpListener, TcpStream};
use std::os::unix::fs::PermissionsExt as _;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Output, Stdio};
use std::time::Duration;

use crate::graph::{self, Area};

fn repository() -> &'static Path {
    Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap()
}

/// A script of a workflow, to run in `cwd` with the variables a workflow gives it.
fn script(path: &str, cwd: &Path, env: &[(&str, &str)]) -> Command {
    let mut command = Command::new("bash");
    command
        .arg(repository().join(path))
        .current_dir(cwd)
        .env_remove("GITHUB_TOKEN")
        .env_remove("GIT_DIR")
        .env_remove("GIT_INDEX_FILE")
        .envs(env.iter().copied());
    command
}

fn text(output: &Output) -> String {
    format!(
        "{}{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    )
}

/// Runs `command` with `input` and returns its standard output, failing when it fails.
fn answer(command: &mut Command, input: &str) -> String {
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(input.as_bytes())
        .unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(output.status.success(), "{}", text(&output));
    String::from_utf8(output.stdout).unwrap()
}

/// What `plan.sh` answers for a change of `files`, each with how it changed: the parts, and whether it
/// edits what only the night writes.
fn plan(files: &[(&str, &str)], env: &[(&str, &str)]) -> (Vec<String>, bool) {
    let changes: String = files
        .iter()
        .map(|(status, file)| format!("{status}\t{file}\n"))
        .collect();
    let printed = answer(
        &mut script(".github/ci/plan.sh", repository(), env),
        &changes,
    );
    let value = |name: &str| {
        printed
            .lines()
            .find_map(|line| line.strip_prefix(name)?.strip_prefix('='))
            .unwrap()
    };
    (
        serde_json::from_str(value("parts")).unwrap(),
        value("edits-list") == "true",
    )
}

fn parts(files: &[&str]) -> Vec<String> {
    let files: Vec<_> = files.iter().map(|file| ("M", *file)).collect();
    plan(&files, &[]).0
}

const EVERY_PART: [&str; 6] = [
    "fast",
    "kotlin",
    "panel",
    "rust",
    "journeys-browser",
    "journeys-game",
];

#[test]
fn a_ready_pull_request_runs_only_the_parts_its_change_can_touch() {
    assert_eq!(
        parts(&["panel/lib/a.dart", "README.md"]),
        ["fast", "panel", "journeys-browser"]
    );
    assert_eq!(
        parts(&["services/runtime/realm/src/main/kotlin/A.kt"]),
        ["fast", "kotlin", "journeys-browser", "journeys-game"]
    );
    assert_eq!(
        parts(&["backend/access/src/lib.rs"]),
        ["fast", "rust", "journeys-browser", "journeys-game"]
    );
    assert_eq!(parts(&["documentation/docs/a.mdx"]), ["fast"]);
    assert_eq!(parts(&["skir-src/kernel/v1/kernel.skir"]), EVERY_PART);
    assert!(parts(&["docs/design/a.md", "services/AGENTS.md", "LICENSE"]).is_empty());
}

/// The plan decides without a built xtask, so it has a table of its own; this holds the two together.
#[test]
fn the_plan_knows_every_file_the_check_graph_knows() {
    let part_of = |area: Area| match area {
        Area::Services => Some("kotlin"),
        Area::Panel | Area::PanelApp => Some("panel"),
        Area::Backend | Area::Components => Some("rust"),
        Area::RealmScale => None,
        _ => Some("fast"),
    };
    for file in [
        "services/build.gradle.kts",
        "services/protocol/generate.ts",
        "backend/Cargo.toml",
        "panel/pubspec.yaml",
        "documentation/docs/a.md",
        "rules/a.yml",
        "rule-tests/a.yml",
        "sgconfig.yml",
        "commit-scopes.json",
        "xtask/src/main.rs",
        "harness/infrastructure.toml",
        ".cargo/config.toml",
        ".github/workflows/ci.yml",
        "devenv.lock",
        "nix/default.nix",
        "skir-src/a.skir",
        "skir.yml",
        "package.json",
        "bun.lock",
        "docs/a.md",
        "tools/a",
    ] {
        let planned = parts(&[file]);
        for step in graph::affected(graph::select(&[]), &[PathBuf::from(file)]) {
            if let Some(part) = part_of(step.area) {
                assert!(planned.iter().any(|it| it == part), "{file} needs {part}");
            }
        }
    }
}

#[test]
fn a_draft_runs_no_part_and_a_run_by_hand_runs_them_all() {
    assert!(
        plan(&[("M", "panel/lib/a.dart")], &[("DRAFT", "true")])
            .0
            .is_empty()
    );
    assert_eq!(plan(&[], &[("EVERY", "true")]).0, EVERY_PART);
}

#[test]
fn only_a_change_to_what_the_night_wrote_counts_as_editing_the_list() {
    let edits = |status, file| plan(&[(status, file)], &[("DRAFT", "true")]).1;
    assert!(edits("M", "harness/short-list.toml"));
    assert!(edits("D", "harness/quarantine.toml"));
    // The first list has to come from somewhere.
    assert!(!edits("A", "harness/short-list.toml"));
    assert!(!edits("M", "harness/test-rules.toml"));
}

/// Whether the gate passes for the results of the plan, the title and the ready parts.
fn gate(results: [&str; 3], parts: &str, edits_list: bool) -> bool {
    let [plan, title, ready] = results;
    script(
        ".github/ci/gate.sh",
        repository(),
        &[
            ("PLAN", plan),
            ("TITLE", title),
            ("READY", ready),
            ("PARTS", parts),
            ("EDITS_LIST", &edits_list.to_string()),
        ],
    )
    .output()
    .unwrap()
    .status
    .success()
}

#[test]
fn the_gate_passes_only_when_everything_planned_passed() {
    let some = r#"["fast"]"#;
    assert!(gate(["success"; 3], some, false));
    assert!(gate(["success", "success", "skipped"], "[]", false));

    assert!(!gate(["success"; 3], some, true));
    assert!(!gate(["success", "failure", "success"], some, false));
    // `cancelled` is also how a job ends that ran into its own time limit.
    for ready in ["failure", "cancelled", "skipped"] {
        assert!(!gate(["success", "success", ready], some, false), "{ready}");
    }
    assert!(!gate(["failure", "success", "skipped"], "", false));
}

/// A workflow as JSON.
fn workflow(name: &str) -> serde_json::Value {
    let output = Command::new("python3")
        .args(["-c", "import json, sys, yaml; json.dump(yaml.load(open(sys.argv[1]), yaml.BaseLoader), sys.stdout)"])
        .arg(repository().join(".github/workflows").join(name))
        .output()
        .unwrap();
    assert!(output.status.success(), "{}", text(&output));
    serde_json::from_slice(&output.stdout).unwrap()
}

fn minutes(limited: &serde_json::Value) -> Option<u32> {
    limited["timeout-minutes"].as_str()?.parse().ok()
}

/// GitHub ends the jobs of a replaced run and a job that ran into its own limit the same way, as
/// `cancelled`. So the gate leaves out a cancelled run, and a part that hangs has to fail before its
/// job's limit: on the limit of a step.
#[test]
fn a_replaced_run_has_no_gate_and_a_hung_part_still_fails_one() {
    let ci = workflow("ci.yml");
    assert_eq!(ci["concurrency"]["cancel-in-progress"], "true");
    assert_eq!(ci["jobs"]["gate"]["if"], "${{ !cancelled() }}");

    for job in ["title", "ready"] {
        let job = &ci["jobs"][job];
        let steps = job["steps"].as_array().unwrap();
        let limits: u32 = steps.iter().filter_map(minutes).sum();
        assert!(limits < minutes(job).unwrap());
        for step in steps {
            let runs_long = step["run"]
                .as_str()
                .is_some_and(|run| run.contains("in-shell"))
                || step["uses"]
                    .as_str()
                    .is_some_and(|uses| uses.starts_with("./"));
            assert!(!runs_long || minutes(step).is_some(), "no limit: {step}");
        }
    }
}

#[test]
fn no_merge_starts_a_run() {
    for entry in fs::read_dir(repository().join(".github/workflows")).unwrap() {
        let name = entry.unwrap().file_name().into_string().unwrap();
        // The documentation has its own owner, and this only publishes a preview when the site changed.
        if name == "docs.yml" {
            continue;
        }
        let push = &workflow(&name)["on"]["push"];
        // Nobody merges version 1 into `develop`; what runs there belongs to 0.9.
        let only_old = push["branches"] == serde_json::json!(["develop"]);
        assert!(push.is_null() || only_old, "{name}: {push}");
    }
}

/// A `gh` on PATH that knows one last night and keeps the statuses put on its commit.
fn github(folder: &Path, night: &str) -> String {
    let gh = folder.join("gh");
    fs::write(
        &gh,
        format!(
            r#"#!/usr/bin/env bash
statuses="{folder}/statuses"
touch "$statuses"
case "$*" in
  *commits/test-history*) {night} ;;
  *statuses?per_page*) head -n 1 "$statuses" ;;
  *-f\ state=*) echo $(($(wc -l < "$statuses") + 7)) | tee -a "$statuses" ;;
esac
"#,
            folder = folder.display()
        ),
    )
    .unwrap();
    fs::set_permissions(&gh, fs::Permissions::from_mode(0o755)).unwrap();
    format!("{}:{}", folder.display(), std::env::var("PATH").unwrap())
}

#[test]
fn a_late_night_is_told_once() {
    const HOUR: u64 = 3600;
    let late = |path: &str, hours: u64| {
        let now = (1_000_000 + hours * HOUR).to_string();
        let env = [("PATH", path), ("NOW", &now), ("GITHUB_REPOSITORY", "a/b")];
        answer(
            &mut script(".github/ci/night-late.sh", repository(), &env),
            "",
        )
        .contains("late=true")
    };
    let folder = tempfile::tempdir().unwrap();
    let path = github(folder.path(), r"printf 'abc\t1000000\n'");
    assert!(!late(&path, 36));
    assert!(late(&path, 37));
    assert!(!late(&path, 40));

    // Before the first night there is nothing to be late.
    let none = tempfile::tempdir().unwrap();
    assert!(!late(&github(none.path(), "exit 1"), 1000));
}

fn git(cwd: &Path, args: &[&str]) -> String {
    let output = Command::new("git")
        .args([
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@t",
            "-c",
            "core.hooksPath=/dev/null",
        ])
        .args(args)
        .current_dir(cwd)
        .env_remove("GIT_DIR")
        .env_remove("GIT_INDEX_FILE")
        .output()
        .unwrap();
    assert!(output.status.success(), "git {args:?}: {}", text(&output));
    String::from_utf8(output.stdout).unwrap().trim().to_owned()
}

/// A repository with one commit on `features/v1`, and a night's checkout of it.
fn night() -> (tempfile::TempDir, PathBuf, PathBuf) {
    let folder = tempfile::tempdir().unwrap();
    let origin = folder.path().join("origin");
    let checkout = folder.path().join("checkout");
    fs::create_dir_all(origin.join("harness")).unwrap();
    fs::write(origin.join("harness/quarantine.toml"), "old\n").unwrap();
    git(
        &origin,
        &["init", "--quiet", "--initial-branch", "features/v1"],
    );
    git(&origin, &["add", "."]);
    git(&origin, &["commit", "--quiet", "-m", "first"]);
    git(folder.path(), &["clone", "--quiet", "origin", "checkout"]);
    git(&checkout, &["checkout", "--quiet", "--detach"]);
    // Somebody pushes to a bare repository; this one stays off the branch instead.
    git(&origin, &["checkout", "--quiet", "--detach"]);
    (folder, origin, checkout)
}

fn history(checkout: &Path, args: &[&str]) {
    answer(
        script(".github/ci/history.sh", checkout, &[]).args(args),
        "",
    );
}

#[test]
fn the_facts_of_each_night_add_to_the_history_branch() {
    let (folder, origin, checkout) = night();
    for date in ["2027-01-01", "2027-01-02"] {
        let facts = folder.path().join(date);
        history(&checkout, &["take", facts.to_str().unwrap()]);
        fs::write(facts.join(date), "facts").unwrap();
        history(&checkout, &["keep", facts.to_str().unwrap(), "facts"]);
        git(
            &checkout,
            &["worktree", "remove", "--force", facts.to_str().unwrap()],
        );
    }
    assert_eq!(
        git(&origin, &["ls-tree", "--name-only", "test-history"]),
        "2027-01-01\n2027-01-02"
    );
    assert_eq!(git(&origin, &["rev-list", "--count", "test-history"]), "2");
}

#[test]
fn the_new_list_lands_on_what_was_merged_during_the_night() {
    let (_folder, origin, checkout) = night();
    git(&origin, &["checkout", "--quiet", "features/v1"]);
    fs::write(origin.join("merged"), "during the night").unwrap();
    git(&origin, &["add", "."]);
    git(&origin, &["commit", "--quiet", "-m", "merged"]);
    git(&origin, &["checkout", "--quiet", "--detach"]);

    fs::write(checkout.join("harness/short-list.toml"), "new").unwrap();
    fs::write(checkout.join("harness/quarantine.toml"), "new").unwrap();
    fs::write(checkout.join("left-behind"), "by a build").unwrap();
    history(&checkout, &["list", "features/v1", "the list"]);

    assert_eq!(
        git(&origin, &["ls-tree", "-r", "--name-only", "features/v1"]),
        "harness/quarantine.toml\nharness/short-list.toml\nmerged"
    );
    let tip = git(&origin, &["rev-parse", "features/v1"]);
    git(&checkout, &["fetch", "--quiet", "origin", "features/v1"]);
    git(
        &checkout,
        &["checkout", "--quiet", "--force", "--detach", "FETCH_HEAD"],
    );
    history(&checkout, &["list", "features/v1", "the same list"]);
    assert_eq!(git(&origin, &["rev-parse", "features/v1"]), tip);
}

#[test]
fn a_release_needs_a_proof_and_an_empty_quarantine() {
    let publish = |proof: &str, quarantine: &str| {
        let checkout = tempfile::tempdir().unwrap();
        fs::create_dir(checkout.path().join("harness")).unwrap();
        fs::write(checkout.path().join("harness/quarantine.toml"), quarantine).unwrap();
        let env = [("PROOF", proof), ("COMMIT", "abc")];
        let output = script(".github/ci/publish.sh", checkout.path(), &env)
            .output()
            .unwrap();
        (output.status.success(), text(&output))
    };
    let (passed, said) = publish("success", "# [[case]]\n");
    assert!(passed && said.contains("does not publish yet"), "{said}");
    for unproven in ["failure", "cancelled", "skipped"] {
        assert!(publish(unproven, "").1.contains("no green proof"));
    }
    let (passed, said) = publish("success", "[[case]]\nid = \"a\"\n");
    assert!(!passed && !said.contains("does not publish yet"), "{said}");
}

/// A registry in memory that ends with the test.
struct Registry {
    server: Child,
    address: String,
}

impl Registry {
    fn start() -> Self {
        let port = TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        let address = format!("127.0.0.1:{port}");
        let server = Command::new("crane")
            .args(["registry", "serve", "--address", &address])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let registry = Self { server, address };
        for _ in 0..200 {
            if TcpStream::connect(&registry.address).is_ok() {
                return registry;
            }
            std::thread::sleep(Duration::from_millis(25));
        }
        panic!("the registry did not start");
    }

    /// `layers.sh args` in `checkout`, with unpacked files landing below `root`.
    fn layers(&self, checkout: &Path, root: &Path, args: &[&str]) -> Output {
        let home = checkout.join("home");
        fs::create_dir_all(&home).unwrap();
        script(
            ".github/layers/layers.sh",
            checkout,
            &[
                ("LAYERS_REGISTRY", &format!("http://{}", self.address)),
                ("LAYERS_REPOSITORY", "test/ci"),
                ("LAYERS_ROOT", root.to_str().unwrap()),
                // No tools are packed here, and what is unpacked as root is not the job's to write to.
                ("LAYERS_SUDO", "false"),
                ("HOME", home.to_str().unwrap()),
                ("RUNNER_TEMP", checkout.to_str().unwrap()),
                ("RUSTC_WRAPPER", home.join("sccache").to_str().unwrap()),
            ],
        )
        .args(args)
        .output()
        .unwrap()
    }
}

impl Drop for Registry {
    fn drop(&mut self) {
        let _ = self.server.kill();
        let _ = self.server.wait();
    }
}

/// A checkout whose Gradle downloads one library.
fn library_checkout(version: &str) -> tempfile::TempDir {
    let checkout = tempfile::tempdir().unwrap();
    git(checkout.path(), &["init", "--quiet"]);
    fs::create_dir(checkout.path().join("services")).unwrap();
    fs::write(checkout.path().join("services/libs.versions.toml"), version).unwrap();
    git(checkout.path(), &["add", "."]);
    let library = checkout.path().join("home/.gradle/caches/modules-2");
    fs::create_dir_all(&library).unwrap();
    fs::write(library.join("library.jar"), version).unwrap();
    checkout
}

#[test]
fn a_layer_is_found_by_the_files_that_decide_what_is_in_it() {
    let registry = Registry::start();
    let root = tempfile::tempdir().unwrap();
    let writer = library_checkout("one");
    let missing = |checkout: &Path| {
        let output = registry.layers(checkout, root.path(), &["missing", "gradle"]);
        String::from_utf8(output.stdout).unwrap().trim() == "gradle"
    };
    assert!(missing(writer.path()));
    let pushed = registry.layers(writer.path(), root.path(), &["push", "gradle"]);
    assert!(pushed.status.success(), "{}", text(&pushed));

    assert!(!missing(writer.path()));
    assert!(!missing(library_checkout("one").path()));
    assert!(missing(library_checkout("two").path()));
}

/// Tools of another toolchain prove nothing, so a job that finds none for its own has to know. What it
/// can download or make itself only makes it slower.
#[test]
fn a_job_without_packed_tools_is_told_and_still_gets_its_libraries() {
    let registry = Registry::start();
    let root = tempfile::tempdir().unwrap();
    let checkout = library_checkout("one");
    let pushed = registry.layers(checkout.path(), root.path(), &["push", "gradle"]);
    assert!(pushed.status.success(), "{}", text(&pushed));

    let pulled = registry.layers(checkout.path(), root.path(), &["pull", "kotlin"]);
    assert_eq!(pulled.status.code(), Some(3), "{}", text(&pulled));
    let library = checkout
        .path()
        .join("home/.gradle/caches/modules-2/library.jar");
    let unpacked = root.path().join(library.strip_prefix("/").unwrap());
    assert_eq!(fs::read_to_string(unpacked).unwrap(), "one");

    let pulled = registry.layers(checkout.path(), root.path(), &["pull", "full"]);
    assert!(pulled.status.success(), "{}", text(&pulled));
}

/// Two jobs that each make another source at the same time both keep theirs.
#[test]
fn the_generated_sources_of_every_job_are_kept_together() {
    let registry = Registry::start();
    // Every runner has the checkout at the same path, so one folder stands for each fresh runner.
    let checkout = library_checkout("one");
    let runner = |args: &[&str]| {
        let output = registry.layers(checkout.path(), Path::new("/"), args);
        assert!(output.status.success(), "{}", text(&output));
        text(&output)
    };
    let kept = checkout.path().join(".xtask/sources/recipe/panel");
    for digest in ["first", "second"] {
        fs::create_dir_all(kept.join(digest)).unwrap();
        fs::write(kept.join(digest).join("manifest"), digest).unwrap();
        assert!(runner(&["push", "sources"]).contains("sources: packed"));
        fs::remove_dir_all(checkout.path().join(".xtask")).unwrap();
    }

    runner(&["pull", "full"]);
    for digest in ["first", "second"] {
        let manifest = kept.join(digest).join("manifest");
        assert_eq!(fs::read_to_string(manifest).unwrap(), digest);
    }
    assert!(runner(&["push", "sources"]).contains("nothing new"));
}

/// A compiler cache whose job compiled `crates` crates it did not have.
fn compiler_cache(checkout: &Path, crates: u32) {
    let sccache = checkout.join("home/sccache");
    let stats = format!(r#"{{"stats":{{"cache_misses":{{"counts":{{"Rust":{crates}}}}}}}}}"#);
    fs::write(&sccache, format!("#!/bin/sh\necho '{stats}'\n")).unwrap();
    fs::set_permissions(&sccache, fs::Permissions::from_mode(0o755)).unwrap();
}

/// Before the first night nobody has packed a compiler cache, and a job that starts without one has
/// nothing to pack either.
#[test]
fn a_job_that_finds_no_compiler_cache_starts_one_and_leaves_it_to_the_next() {
    let registry = Registry::start();
    let checkout = library_checkout("one");
    let layers = |args: &[&str]| text(&registry.layers(checkout.path(), Path::new("/"), args));
    let cache = checkout.path().join("home/.cache/sccache");
    assert!(layers(&["pull", "rust"]).contains("sccache: not packed"));
    assert!(cache.is_dir());

    fs::write(cache.join("crate"), "compiled").unwrap();
    compiler_cache(checkout.path(), 20);
    assert!(layers(&["push", "sccache"]).contains("nothing new"));
    compiler_cache(checkout.path(), 900);
    assert!(layers(&["push", "sccache"]).contains("sccache: packed"));

    fs::remove_dir_all(&cache).unwrap();
    // The journeys take it when no job has finished their builds yet.
    layers(&["pull", "journeys-game"]);
    assert_eq!(fs::read_to_string(cache.join("crate")).unwrap(), "compiled");
}

#[test]
fn builds_are_packed_only_when_all_of_them_finished() {
    let registry = Registry::start();
    let checkout = library_checkout("one");
    let push = || {
        let output = registry.layers(checkout.path(), Path::new("/"), &["push", "builds"]);
        text(&output)
    };
    let builds = checkout.path().join(".xtask/builds");
    fs::create_dir_all(&builds).unwrap();
    fs::write(builds.join("components.stamp"), "").unwrap();
    assert!(push().contains("nothing new"));
    fs::write(builds.join("typewriter-stack.stamp"), "").unwrap();
    assert!(push().contains("builds: packed"));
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
        .join(".github/layers/panel-builders.sh");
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
