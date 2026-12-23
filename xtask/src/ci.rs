//! Tests of what CI's workflows decide outside xtask, before a job has it built.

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
