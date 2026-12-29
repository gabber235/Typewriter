//! The `tooling` branch: fixes to the harness that open branches take in without the rest of the
//! trunk. A check says which of them this branch lacks, so a fix made once is not made again.

use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result};

use crate::process::Group;
use crate::review::change::git;
use crate::{CommandExt as _, Context};

const FIXES: &str = "refs/remotes/origin/tooling";
const TRUNK: &str = "refs/remotes/origin/features/v1";
/// How long the fetched branch counts as current, so a check does not wait for the network each time.
const FRESH: Duration = Duration::from_secs(30 * 60);
const FETCH_LIMIT: Duration = Duration::from_secs(10);

/// Names the tooling fixes this branch lacks and how to take them in. Never fails a command: a check
/// is as valid without them.
pub fn warn(ctx: &Context) {
    if std::env::var_os("CI").is_some() {
        return;
    }
    if let Err(error) = refresh(ctx) {
        eprintln!("tooling: cannot fetch the newest fixes: {error:#}");
    }
    match missing(ctx) {
        Ok(fixes) if fixes.is_empty() => {}
        Ok(fixes) => {
            eprintln!(
                "tooling: this branch lacks {} harness fixes. Run `git merge origin/tooling` before \
                 working around a harness problem:",
                fixes.len()
            );
            for fix in fixes {
                eprintln!("  {fix}");
            }
            if let Ok(older @ 1..) = trunk_commits(ctx) {
                eprintln!(
                    "tooling: this branch is older than the fixes, so the merge also brings {older} \
                     commits of the trunk"
                );
            }
        }
        Err(error) => eprintln!("tooling: cannot tell which fixes this branch lacks: {error:#}"),
    }
}

/// Fetches the branch when the last fetch by any worktree is too old. The stamp is written first, so
/// checks that start together fetch once and an unreachable remote is not asked again at once.
fn refresh(ctx: &Context) -> Result<()> {
    let stamp = common_dir(ctx)?.join("typewriter-tooling-fetched");
    let fresh = fs::metadata(&stamp)
        .and_then(|stamp| stamp.modified())
        .is_ok_and(|at| at.elapsed().is_ok_and(|age| age < FRESH));
    if fresh {
        return Ok(());
    }
    File::create(&stamp).with_context(|| format!("cannot write {}", stamp.display()))?;
    // Pruning forgets the branch once it is deleted, which ends the warning everywhere. Unlike a plain
    // name, the pattern is no error when the branch is gone.
    let mut fetch = git(
        ctx,
        &[
            "fetch",
            "--quiet",
            "--prune",
            "origin",
            "+refs/heads/tooling*:refs/remotes/origin/tooling*",
        ],
    );
    fetch
        .env("GIT_TERMINAL_PROMPT", "0")
        .stdin(Stdio::null())
        .stderr(Stdio::null());
    let status = Group::spawn(&mut fetch)?.wait(Some(Instant::now() + FETCH_LIMIT))?;
    anyhow::ensure!(status.success(), "git fetch exited with {status}");
    Ok(())
}

fn common_dir(ctx: &Context) -> Result<PathBuf> {
    let dir = git(ctx, &["rev-parse", "--git-common-dir"]).output_text()?;
    Ok(ctx.root.join(Path::new(dir.trim())))
}

/// The titles of the fixes on the branch that neither `HEAD` nor a commit message of this branch
/// contains. The trunk squashes a pull request, so a fix that arrived through it is another commit
/// and only its title, alone or in the list of a squash, tells it is there.
fn missing(ctx: &Context) -> Result<Vec<String>> {
    let exists = |name: &str| {
        git(ctx, &["rev-parse", "--verify", "--quiet", name])
            .stdout(Stdio::null())
            .status()
            .is_ok_and(|status| status.success())
    };
    if !exists(FIXES) {
        return Ok(Vec::new());
    }
    let mut unmerged = git(
        ctx,
        &["log", "--no-merges", "--format=%s", FIXES, "--not", "HEAD"],
    );
    if exists(TRUNK) {
        unmerged.arg(TRUNK);
    }
    let unmerged = unmerged.output_text()?;
    if unmerged.is_empty() {
        return Ok(Vec::new());
    }
    let base = git(ctx, &["merge-base", "HEAD", FIXES]).output_text()?;
    let range = format!("{}..HEAD", base.trim());
    let messages = git(ctx, &["log", "--format=%B", &range]).output_text()?;
    let present: Vec<&str> = messages.lines().map(title).collect();
    Ok(unmerged
        .lines()
        .map(title)
        .filter(|fix| !present.contains(fix))
        .map(str::to_owned)
        .collect())
}

/// How many commits of the trunk a merge of the fixes brings along, because this branch started
/// before the fixes did.
fn trunk_commits(ctx: &Context) -> Result<usize> {
    let start = git(ctx, &["merge-base", FIXES, TRUNK]).output_text()?;
    let range = format!("HEAD..{}", start.trim());
    Ok(git(ctx, &["rev-list", "--count", &range])
        .output_text()?
        .trim()
        .parse()?)
}

/// The title in a line of a commit message, without the bullet of a squash's list and without the
/// pull request GitHub appends.
fn title(line: &str) -> &str {
    let line = line.trim().trim_start_matches("* ");
    match line.rsplit_once(" (#") {
        Some((title, number))
            if number
                .strip_suffix(')')
                .is_some_and(|it| it.bytes().all(|byte| byte.is_ascii_digit())) =>
        {
            title
        }
        _ => line,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::TempRoot;

    /// A repository whose tooling branch holds two fixes, on the commit `work` starts from.
    fn repository() -> TempRoot {
        let root = TempRoot::new();
        root.git(&["init", "--quiet", "--initial-branch=work"]);
        root.commit("feat: start");
        root.git(&["checkout", "--quiet", "-b", "tooling"]);
        root.commit("fix(xtask): first");
        root.commit("fix(xtask): second (#12)");
        root.git(&["update-ref", FIXES, "tooling"]);
        root.git(&["checkout", "--quiet", "work"]);
        root.commit("feat: more");
        root
    }

    #[test]
    fn a_branch_lacks_the_fixes_it_never_took_in() {
        let root = repository();
        assert_eq!(
            missing(&root.ctx).unwrap(),
            ["fix(xtask): second", "fix(xtask): first"]
        );
    }

    #[test]
    fn a_branch_that_merged_the_fixes_lacks_none() {
        let root = repository();
        root.git(&["merge", "--quiet", "--no-edit", FIXES]);
        assert!(missing(&root.ctx).unwrap().is_empty());
    }

    #[test]
    fn a_fix_that_arrived_through_a_squash_is_not_missing() {
        let root = repository();
        root.commit("fix: harness fixes (#30)\n\n* fix(xtask): first\n\n* chore: other");
        assert_eq!(missing(&root.ctx).unwrap(), ["fix(xtask): second"]);
        root.commit("fix(xtask): second (#31)");
        assert!(missing(&root.ctx).unwrap().is_empty());
    }

    #[test]
    fn what_the_trunk_already_had_when_the_fixes_branched_is_no_fix() {
        let root = repository();
        root.git(&["update-ref", TRUNK, "tooling~1"]);
        assert_eq!(missing(&root.ctx).unwrap(), ["fix(xtask): second"]);
    }

    #[test]
    fn deleting_the_branch_ends_the_warning() {
        let upstream = repository();
        let root = upstream.shallow_clone("work");
        root.git(&[
            "fetch",
            "--quiet",
            "--unshallow",
            "origin",
            "tooling:refs/remotes/origin/tooling",
        ]);
        assert!(!missing(&root.ctx).unwrap().is_empty());

        upstream.git(&["branch", "-D", "tooling"]);
        refresh(&root.ctx).unwrap();

        assert!(missing(&root.ctx).unwrap().is_empty());
    }
}
