//! Brings the newest base into a branch, so a check never passes on code nobody will merge into.

use anyhow::{Result, bail};

use crate::review::change::git;
use crate::{CommandExt as _, Context};

/// Where every change goes.
pub const BASE: &str = "origin/features/v1";

#[derive(Debug, PartialEq, Eq)]
pub enum Newest {
    /// The branch holds every commit of the base.
    In,
    /// The base came in just now and changed the harness that runs this.
    AnotherHarness,
    /// The files that need a person. The branch is as it was.
    Conflicts(Vec<String>),
}

/// What the program that runs now was built from.
const HARNESS: [&str; 2] = ["xtask", ".cargo"];

pub fn merge(ctx: &Context) -> Result<Newest> {
    let is_merging = || -> Result<bool> {
        Ok(
            git(ctx, &["rev-parse", "--quiet", "--verify", "MERGE_HEAD"])
                .output()?
                .status
                .success(),
        )
    };
    // Whatever goes wrong below undoes its own merge, which must never be somebody's half finished one.
    if is_merging()? {
        bail!("NOT READY. A merge is open here. Commit it, then run this again.");
    }
    if let Err(error) = git(ctx, &["fetch", "--quiet", "origin", "features/v1"]).output_text() {
        eprintln!(
            "cannot ask for the newest {BASE}, so this checks the one from before: {error:#}"
        );
    }
    let holds = |commit: &str| -> Result<bool> {
        Ok(git(ctx, &["merge-base", "--is-ancestor", commit, "HEAD"])
            .status()?
            .success())
    };
    if holds(BASE)? {
        return Ok(Newest::In);
    }
    let before = git(ctx, &["rev-parse", "HEAD"]).output_text()?;
    // Git changes nothing when an uncommitted edit is in the way.
    let merged = git(ctx, &["merge", "--quiet", "--no-edit", BASE]).output()?;
    if merged.status.success() {
        println!("merged the newest {BASE}");
        let same = git(ctx, &["diff", "--quiet", before.trim(), "HEAD", "--"])
            .args(HARNESS)
            .status()?
            .success();
        return Ok(if same {
            Newest::In
        } else {
            Newest::AnotherHarness
        });
    }
    if !is_merging()? {
        bail!(
            "NOT READY. The newest {BASE} cannot be merged in: {}\nCommit your edits, then run this again.",
            String::from_utf8_lossy(&merged.stderr).trim()
        );
    }
    let files: Vec<String> = git(ctx, &["diff", "--name-only", "--diff-filter=U"])
        .output_text()?
        .lines()
        .map(str::to_owned)
        .collect();
    git(ctx, &["merge", "--abort"]).run()?;
    if files.is_empty() {
        bail!(
            "NOT READY. The newest {BASE} merges, but its merge commit was refused: {}",
            String::from_utf8_lossy(&merged.stderr).trim()
        );
    }
    Ok(Newest::Conflicts(files))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::TempRoot;

    /// A checkout on `work` whose origin has `features/v1` with `base.txt`.
    fn checkout() -> (TempRoot, TempRoot) {
        let origin = TempRoot::new();
        origin.git(&["init", "--quiet", "--initial-branch=features/v1"]);
        origin.write("base.txt", "one\n");
        origin.git(&["add", "."]);
        origin.commit("feat: start");
        let work = TempRoot::new();
        work.git(&["init", "--quiet", "--initial-branch=work"]);
        work.git(&["config", "user.name", "t"]);
        work.git(&["config", "user.email", "t@t"]);
        work.git(&["config", "commit.gpgsign", "false"]);
        work.git(&[
            "remote",
            "add",
            "origin",
            &origin.path("").display().to_string(),
        ]);
        work.git(&["fetch", "--quiet", "origin"]);
        work.git(&["reset", "--quiet", "--hard", BASE]);
        (origin, work)
    }

    fn advance(origin: &TempRoot, text: &str) {
        origin.write("base.txt", text);
        origin.git(&["add", "."]);
        origin.commit("feat: more");
    }

    #[test]
    fn the_newest_base_comes_in_beside_uncommitted_edits() {
        let (origin, work) = checkout();
        advance(&origin, "two\n");
        work.write("mine.txt", "edit\n");
        assert_eq!(merge(&work.ctx).unwrap(), Newest::In);
        assert_eq!(
            std::fs::read_to_string(work.path("base.txt")).unwrap(),
            "two\n"
        );
        assert_eq!(
            std::fs::read_to_string(work.path("mine.txt")).unwrap(),
            "edit\n"
        );
    }

    #[test]
    fn a_base_with_another_harness_says_so() {
        let (origin, work) = checkout();
        origin.write("xtask/src/main.rs", "new");
        advance(&origin, "two\n");
        assert_eq!(merge(&work.ctx).unwrap(), Newest::AnotherHarness);
        assert_eq!(merge(&work.ctx).unwrap(), Newest::In);
    }

    #[test]
    fn a_merge_somebody_is_resolving_is_left_alone() {
        let (origin, work) = checkout();
        advance(&origin, "two\n");
        work.write("base.txt", "mine\n");
        work.git(&["add", "."]);
        work.commit("feat: mine");
        work.git(&["fetch", "--quiet", "origin"]);
        git(&work.ctx, &["merge", "--quiet", BASE])
            .output()
            .unwrap();
        work.write("base.txt", "both\n");
        work.git(&["add", "."]);
        let error = merge(&work.ctx).unwrap_err().to_string();
        assert!(error.contains("A merge is open"), "{error}");
        assert_eq!(
            std::fs::read_to_string(work.path("base.txt")).unwrap(),
            "both\n"
        );
        work.git(&["rev-parse", "--verify", "MERGE_HEAD"]);
    }

    #[test]
    fn a_conflict_is_named_and_leaves_the_branch_as_it_was() {
        let (origin, work) = checkout();
        advance(&origin, "two\n");
        work.write("base.txt", "mine\n");
        work.git(&["add", "."]);
        work.commit("feat: mine");
        let before = work.git(&["rev-parse", "HEAD"]);
        assert_eq!(
            merge(&work.ctx).unwrap(),
            Newest::Conflicts(vec!["base.txt".to_owned()])
        );
        assert_eq!(work.git(&["rev-parse", "HEAD"]), before);
        assert_eq!(work.git(&["status", "--porcelain"]), "");
    }

    #[test]
    fn an_uncommitted_edit_in_the_way_is_kept_and_named() {
        let (origin, work) = checkout();
        advance(&origin, "two\n");
        work.write("base.txt", "edit\n");
        let error = merge(&work.ctx).unwrap_err().to_string();
        assert!(error.contains("Commit your edits"), "{error}");
        assert_eq!(
            std::fs::read_to_string(work.path("base.txt")).unwrap(),
            "edit\n"
        );
    }
}
