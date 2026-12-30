//! Gradle daemons between two builds. One keeps gigabytes for hours after its build, which the next build in
//! its worktree uses again and everybody else waits for.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use anyhow::Result;

use super::usage;
use crate::review::change::git;
use crate::{CommandExt as _, Context};

/// A Gradle daemon and what it started.
pub(super) struct Daemon {
    pub id: u32,
    /// Where its last build ran.
    pub folder: PathBuf,
    pub processes: Vec<u32>,
    pub holds_mb: u64,
}

/// What the daemon of each worktree in `worktrees` holds. A run there needs that much less: what it needs was
/// measured with that daemon.
pub(super) fn kept(daemons: &[Daemon], worktrees: &[PathBuf]) -> HashMap<PathBuf, u64> {
    worktrees
        .iter()
        .map(|worktree| {
            let holds = daemons
                .iter()
                .filter(|it| it.folder.starts_with(worktree))
                .map(|it| it.holds_mb)
                .sum();
            (worktree.clone(), holds)
        })
        .collect()
}

/// Ends the daemons that build nothing in this repository's worktrees, but for those in `spared`. Only
/// Gradle knows which are idle: one that runs a server by hand may use as little.
pub(super) fn make(ctx: &Context, spared: &[PathBuf]) -> Result<()> {
    let listed = git(ctx, &["worktree", "list", "--porcelain"]).output_text()?;
    let ours: Vec<&Path> = listed
        .lines()
        .filter_map(|line| line.strip_prefix("worktree ").map(Path::new))
        .collect();
    let daemons: Vec<Daemon> = usage::daemons()
        .into_iter()
        .filter(|it| ours.iter().any(|root| it.folder.starts_with(root)))
        .filter(|it| !spared.iter().any(|root| it.folder.starts_with(root)))
        .collect();
    if daemons.is_empty() {
        return Ok(());
    }
    let idle = idle(
        &ctx.tool("services", "./gradlew", &["--status"])
            .output_text()?,
    );
    for daemon in daemons.iter().filter(|it| idle.contains(&it.id)) {
        eprintln!(
            "ended the idle Gradle daemon of {}, which held {:.1} GB",
            daemon.folder.display(),
            daemon.holds_mb as f64 / 1024.0
        );
        for process in &daemon.processes {
            usage::end(*process);
        }
    }
    Ok(())
}

/// The processes `gradlew --status` calls idle.
fn idle(status: &str) -> Vec<u32> {
    status
        .lines()
        .filter_map(|line| {
            let mut words = line.split_whitespace();
            let id = words.next()?.parse().ok()?;
            (words.next()? == "IDLE").then_some(id)
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_daemon_gradle_calls_idle_may_end() {
        let status = "   PID STATUS\tINFO\n 41 IDLE     9.9.4\n 42 BUSY     9.9.4\n 43 STOPPED  (other)\n\n\
                      Only Daemons for the current Gradle version are displayed.\n";
        assert_eq!(idle(status), [41]);
    }

    #[test]
    fn a_worktree_keeps_what_its_own_daemon_holds() {
        let daemon = |folder: &str, holds_mb| Daemon {
            id: 1,
            folder: PathBuf::from(folder),
            processes: vec![1],
            holds_mb,
        };
        let daemons = [daemon("/a/services", 5000), daemon("/b/services", 3000)];
        let kept = kept(&daemons, &[PathBuf::from("/a"), PathBuf::from("/c")]);
        assert_eq!(kept[Path::new("/a")], 5000);
        assert_eq!(kept[Path::new("/c")], 0);
    }
}
