//! Gradle daemons between two builds. One keeps gigabytes for hours after its build. The next build takes it
//! over, whatever worktree that is in, and everything else would wait for its memory.

use super::usage;

/// A Gradle daemon that builds nothing, with what it started.
pub(super) struct Idle {
    pub id: u32,
    pub processes: Vec<u32>,
    pub holds_mb: u64,
}

pub(super) fn held_by(daemons: &[Idle]) -> u64 {
    daemons.iter().map(|it| it.holds_mb).sum()
}

/// Ends `daemons`, but for one that got work since they were read.
pub(super) fn make(daemons: &[Idle]) {
    for daemon in daemons {
        if !usage::is_idle_daemon(daemon.id) {
            continue;
        }
        eprintln!(
            "ended an idle Gradle daemon, which held {:.1} GB",
            daemon.holds_mb as f64 / 1024.0
        );
        for process in &daemon.processes {
            usage::end(*process);
        }
    }
}
