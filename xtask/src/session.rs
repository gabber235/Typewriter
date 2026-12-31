//! Commands whose daemons outlive the session that started them.
//!
//! Every worktree of a machine shares one Gradle daemon, and systemd stops all processes of a scope when
//! the scope ends, for example an agent's session or a terminal window. A daemon in the scope of the
//! session that happened to build first would take the builds of all others down with it. So a build that
//! can start a daemon gets a scope of its own. An interrupt still reaches it, since it stays in the process
//! group the harness made for it.

use std::path::Path;

/// What starts a command in a scope of its own, where it keeps its terminal, folder, environment and exit
/// code.
const OWN_SCOPE: &[&str] = &[
    "systemd-run",
    "--user",
    "--scope",
    "--quiet",
    "--collect",
    // Otherwise it fills in the variables of the command itself, before any shell sees them.
    "--expand-environment=no",
    "--",
];

/// The start of a command line for a build whose daemons must outlive this session: empty where no session
/// can take them down, as in CI or on a machine without systemd.
pub fn launcher() -> &'static [&'static str] {
    // Only Linux has the file, and only there a session ends this way.
    let session = std::fs::read_to_string("/proc/self/cgroup")
        .is_ok_and(|cgroup| ends_with_a_session(&cgroup));
    let manager = std::env::var_os("XDG_RUNTIME_DIR")
        .is_some_and(|runtime| Path::new(&runtime).join("systemd/private").exists());
    if std::env::var_os("CI").is_none() && manager && session {
        OWN_SCOPE
    } else {
        &[]
    }
}

/// Whether the process `cgroup` places is in a scope, which ends with what started it.
fn ends_with_a_session(cgroup: &str) -> bool {
    cgroup.lines().any(|line| line.ends_with(".scope"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_process_in_a_scope_ends_with_its_session() {
        assert!(ends_with_a_session(
            "0::/user.slice/user-1000.slice/user@1000.service/app.slice/agent-1.scope\n"
        ));
        assert!(!ends_with_a_session("0::/system.slice/runner.service\n"));
        assert!(!ends_with_a_session("0::/\n"));
        assert!(!ends_with_a_session(""));
    }
}
