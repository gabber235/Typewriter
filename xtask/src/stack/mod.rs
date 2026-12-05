//! The worktree's Typewriter stack, up for exactly as long as one command needs it.
//!
//! Each service runs in its own process group with its output in `.xtask/state/stack/logs`.
//! Dropping [`Stack`] sends SIGTERM to every group and SIGKILL after five seconds, so a failing,
//! timed out or interrupted command never leaves a stack behind. A group whose leader exits is
//! stopped the same way, so its descendants do not outlive it. A supervisor killed outright
//! leaves its record in the [`Registry`], which `cargo xtask stack gc` reads to kill what it
//! left. devenv's process dependencies are not used: devenv 2.4.0 still has the bugs where an on
//! demand process waits forever and disabled processes start their prerequisites.

pub mod client_configuration;
pub mod spec;
pub mod typewriter;

use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{Read as _, Write as _};
use std::net::{Ipv4Addr, TcpStream};
use std::os::unix::process::CommandExt as _;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result, bail};
use serde::{Deserialize, Serialize};

use self::spec::{
    Built, DynService, PortLease, Probe, Published, Registry, StackContext, StackSpec,
};
use crate::cgroup::Tree;
use crate::e2e::failures::StackEvidence;
use crate::lock::{E2eSlot, HeavyLock};
use crate::process::{self, Group, POLL, STOP_GRACE, Supervisor, interrupted, kill_group};
use crate::{Context, generate};

/// Per run state a new run keeps; everything else in the state directory is cleared.
pub enum Keep {
    /// The broker's operator and account keys, so credentials written by earlier runs and
    /// cached by tools stay valid.
    BrokerKeys,
}

impl Keep {
    fn entry(&self) -> &'static str {
        match self {
            Self::BrokerKeys => "broker-keys",
        }
    }
}

/// Runs `inside` with `spec` up for this worktree. `cargo xtask stack run` calls this.
pub fn run<T>(
    ctx: &Context,
    spec: &StackSpec,
    timeout: Duration,
    inside: impl FnOnce(&mut Stack) -> Result<T>,
) -> Result<T> {
    Ok(run_then(ctx, spec, timeout, None, inside, |_| Ok(()))?.0)
}

/// [`run`], then, once the stack has stopped and every exporter has flushed, copies every
/// service log and the collected spans into `keep` (cleared first), before another run of this
/// worktree can reset the stack state. The end to end suites call this for failure folders; a game
/// run passes its `cgroups` tree, which holds each service in a leaf of its own.
pub fn run_keeping_evidence<T>(
    ctx: &Context,
    spec: &StackSpec,
    timeout: Duration,
    keep: &Path,
    cgroups: Option<&Tree>,
    inside: impl FnOnce(&mut Stack) -> Result<T>,
) -> Result<(T, StackEvidence)> {
    run_then(ctx, spec, timeout, cgroups, inside, |state| {
        StackEvidence::copy(state, keep)
    })
}

/// Runs `inside` with `spec` up, stops the stack, and runs `after` on the stack state while the
/// worktree's slot is still held.
fn run_then<T, U>(
    ctx: &Context,
    spec: &StackSpec,
    timeout: Duration,
    cgroups: Option<&Tree>,
    inside: impl FnOnce(&mut Stack) -> Result<T>,
    after: impl FnOnce(&Path) -> Result<U>,
) -> Result<(T, U)> {
    let order = spec.ordered()?;
    process::install_interrupt_handler();
    let _slot = E2eSlot::acquire(&ctx.root)?;
    let stack_ctx = StackContext::new(
        ctx,
        PortLease::acquire(&Registry::machine(), &ctx.root)?,
        cgroups,
    );
    reset_state(&stack_ctx.state(), &[Keep::BrokerKeys])?;
    let mut stack = Stack::register(&stack_ctx)?;
    let builds = spec.builds();
    let built = if builds.is_empty() {
        Built::default()
    } else {
        // The Gradle build (the Realm host) compiles against the protocol's generated sources too,
        // and starts with the Cargo builds, so they are brought up to date before any build
        // starts; each Cargo build, which brings them up to date itself, then finds them current.
        generate::protocol(ctx)?;
        let _lock = HeavyLock::acquire("stack: building")?;
        stack_ctx.build(&builds)?
    };
    for service in order {
        stack.start(service, &stack_ctx, &built.for_builds(service.builds()))?;
        let mut published = Published::default();
        service.publish(&stack_ctx, &mut published)?;
        // Later services read the clients before they start: typed through
        // `StackContext::clients`, or as files, like the Realm host its `realm.properties`.
        stack_ctx.absorb(service, published)?;
    }
    stack.env = stack_ctx.env();
    stack.deadline = Some(Instant::now() + timeout);
    let inside = inside(&mut stack)?;
    drop(stack);
    Ok((inside, after(&stack_ctx.state())?))
}

impl StackEvidence {
    /// Copies the service logs and the spans and metrics files of the stack `state` into `keep`.
    fn copy(state: &Path, keep: &Path) -> Result<Self> {
        if keep.exists() {
            fs::remove_dir_all(keep).with_context(|| format!("cannot clear {}", keep.display()))?;
        }
        let logs_dir = keep.join("logs");
        fs::create_dir_all(&logs_dir)
            .with_context(|| format!("cannot create {}", logs_dir.display()))?;
        let mut logs = Vec::new();
        for entry in fs::read_dir(state.join("logs"))? {
            let path = entry?.path();
            if path.extension().is_some_and(|extension| extension == "log") {
                let copy = logs_dir.join(path.file_name().context("a log without a name")?);
                fs::copy(&path, &copy)
                    .with_context(|| format!("cannot copy {}", path.display()))?;
                logs.push(copy);
            }
        }
        logs.sort();
        let traces = keep.join(typewriter::TRACES);
        let metrics = keep.join(typewriter::METRICS);
        for (file, copy) in [
            (typewriter::TRACES, &traces),
            (typewriter::METRICS, &metrics),
        ] {
            let collected = state.join("telemetry").join(file);
            if collected.exists() {
                fs::copy(&collected, copy)
                    .with_context(|| format!("cannot copy {}", collected.display()))?;
            }
        }
        Ok(Self {
            logs,
            traces,
            metrics,
        })
    }
}

/// Clears `state` except the entries `keep` names.
fn reset_state(state: &Path, keep: &[Keep]) -> Result<()> {
    fs::create_dir_all(state).with_context(|| format!("cannot create {}", state.display()))?;
    for entry in fs::read_dir(state)? {
        let entry = entry?;
        let path = entry.path();
        let name = entry.file_name();
        if keep.iter().any(|kept| name == kept.entry()) {
            continue;
        }
        if path.is_dir() {
            fs::remove_dir_all(&path)
        } else {
            fs::remove_file(&path)
        }
        .with_context(|| format!("cannot clear {}", path.display()))?;
    }
    fs::create_dir_all(state.join("logs"))?;
    Ok(())
}

/// The running processes of one stack.
pub struct Stack {
    record: StackRecord,
    services: Vec<(&'static str, Child)>,
    logs: PathBuf,
    env: BTreeMap<String, String>,
    deadline: Option<Instant>,
}

impl Stack {
    fn register(ctx: &StackContext) -> Result<Self> {
        let record = StackRecord::read(&ctx.ports.record)?;
        Ok(Self {
            record,
            services: Vec::new(),
            logs: ctx.state().join("logs"),
            env: BTreeMap::new(),
            deadline: None,
        })
    }

    /// Starts `service` and waits until its probe passes.
    fn start(&mut self, service: &dyn DynService, ctx: &StackContext, built: &Built) -> Result<()> {
        let id = service.id().0;
        let mut command = service.command(ctx, built)?;
        // A game run holds each service to its limit in a leaf of its own.
        if let Some(tree) = ctx.cgroups {
            tree.stack_service(id, service.memory_bytes())?
                .place(&mut command)?;
        }
        let log_path = self.logs.join(format!("{id}.log"));
        let log = File::create(&log_path)
            .with_context(|| format!("cannot create {}", log_path.display()))?;
        eprintln!("stack: starting {id}");
        let mut child = command
            .process_group(0)
            // A held stdin keeps interactive hosts, like the loader's console, running.
            .stdin(Stdio::piped())
            .stdout(log.try_clone()?)
            .stderr(log)
            .spawn()
            .with_context(|| format!("cannot start {id}: {}", crate::display(&command)))?;
        self.record.groups.push(child.id());
        self.record.write()?;
        let deadline = Instant::now() + service.startup();
        let probe = service.ready(ctx);
        loop {
            if interrupted() {
                self.services.push((id, child));
                bail!("interrupted while {id} started");
            }
            if let Some(status) = child.try_wait()? {
                // A one shot service is done, but what it started in the background is not.
                process::stop(&mut child);
                self.record.groups.retain(|group| *group != child.id());
                self.record.write()?;
                if status.success() && matches!(probe, Probe::ExitSuccess) {
                    eprintln!("stack: {id} done");
                    return Ok(());
                }
                bail!(
                    "{id} exited with {status} before it was ready{}",
                    tail(&log_path)
                );
            }
            if probe_passes(&probe) {
                eprintln!("stack: {id} ready");
                self.services.push((id, child));
                return Ok(());
            }
            if Instant::now() > deadline {
                self.services.push((id, child));
                bail!(
                    "{id} was not ready within {}s{}",
                    service.startup().as_secs(),
                    tail(&log_path)
                );
            }
            std::thread::sleep(POLL);
        }
    }

    /// Runs `command` against the stack, with the published values in its environment. It is
    /// stopped when the run's time budget ends, when the run is interrupted or when a stack
    /// service dies; whatever it left running is stopped when it exits.
    pub fn run_command(&mut self, command: &mut Command) -> Result<ExitStatus> {
        let mut group = Group::spawn(command.envs(&self.env))?;
        self.record.groups.push(group.id());
        self.record.write()?;
        let outcome = self.supervise(group.child());
        let id = group.id();
        drop(group);
        self.record.groups.retain(|group| *group != id);
        self.record.write()?;
        outcome
    }

    fn supervise(&mut self, child: &mut Child) -> Result<ExitStatus> {
        loop {
            if let Some(status) = child.try_wait()? {
                return Ok(status);
            }
            if interrupted() {
                bail!("interrupted");
            }
            if self
                .deadline
                .is_some_and(|deadline| Instant::now() > deadline)
            {
                bail!("the command ran out of its time budget");
            }
            for (id, service) in &mut self.services {
                if let Some(status) = service.try_wait()? {
                    let log = self.logs.join(format!("{id}.log"));
                    bail!("stack service {id} exited with {status}{}", tail(&log));
                }
            }
            std::thread::sleep(POLL);
        }
    }
}

/// Helpers of the command, like a recorder or a browser driver, are registered too, so `stack gc`
/// stops them after a supervisor killed outright. Their groups stay listed until the stack stops.
impl Supervisor for Stack {
    fn run(&mut self, command: &mut Command) -> Result<ExitStatus> {
        self.run_command(command)
    }

    fn spawn(&mut self, command: &mut Command) -> Result<Group> {
        let group = Group::spawn(command.envs(&self.env))?;
        self.record.groups.push(group.id());
        self.record.write()?;
        Ok(group)
    }
}

impl Drop for Stack {
    fn drop(&mut self) {
        for group in &self.record.groups {
            kill_group(*group, libc::SIGTERM);
        }
        let deadline = Instant::now() + STOP_GRACE;
        while Instant::now() < deadline
            && self
                .services
                .iter_mut()
                .any(|(_, child)| matches!(child.try_wait(), Ok(None)))
        {
            std::thread::sleep(POLL);
        }
        for group in &self.record.groups {
            kill_group(*group, libc::SIGKILL);
        }
        for (_, child) in &mut self.services {
            let _ = child.wait();
        }
        self.record.forget();
        eprintln!("stack: stopped");
    }
}

/// A running stack as the registry knows it: who supervises it and which process groups it
/// started. The record is also the stack's port lease.
#[derive(Serialize, Deserialize)]
pub struct StackRecord {
    #[serde(skip)]
    pub path: PathBuf,
    pub worktree: PathBuf,
    pub owner: u32,
    pub base: u16,
    pub groups: Vec<u32>,
}

impl StackRecord {
    /// Every record in `registry`.
    pub fn all(registry: &Registry) -> Result<Vec<Self>> {
        let Ok(entries) = fs::read_dir(registry.dir()) else {
            return Ok(Vec::new());
        };
        let mut records = Vec::new();
        for entry in entries {
            let path = entry?.path();
            if path
                .extension()
                .is_some_and(|extension| extension == "json")
            {
                records.push(Self::read(&path)?);
            }
        }
        Ok(records)
    }

    pub fn read(path: &Path) -> Result<Self> {
        let text =
            fs::read_to_string(path).with_context(|| format!("cannot read {}", path.display()))?;
        let mut record: Self = serde_json::from_str(&text)
            .with_context(|| format!("{} is not a stack record", path.display()))?;
        record.path = path.to_owned();
        Ok(record)
    }

    pub fn write(&self) -> Result<()> {
        let temporary = self.path.with_extension("tmp");
        fs::write(&temporary, serde_json::to_string_pretty(self)?)
            .with_context(|| format!("cannot write {}", temporary.display()))?;
        fs::rename(&temporary, &self.path)
            .with_context(|| format!("cannot write {}", self.path.display()))
    }

    fn forget(&self) {
        let _ = fs::remove_file(&self.path);
    }
}

/// Kills stacks whose supervisor is gone (an agent killed with SIGKILL) and releases their port
/// blocks.
pub fn gc(registry: &Registry) -> Result<Vec<StackRecord>> {
    let mut removed = Vec::new();
    for record in StackRecord::all(registry)? {
        if !process_alive(record.owner) {
            for group in &record.groups {
                kill_group(*group, libc::SIGKILL);
            }
            record.forget();
            removed.push(record);
        }
    }
    Ok(removed)
}

pub fn process_alive(pid: u32) -> bool {
    let Ok(pid) = libc::pid_t::try_from(pid) else {
        return false;
    };
    // SAFETY: signal 0 only checks that the process exists; it has no memory effects.
    unsafe { libc::kill(pid, 0) == 0 }
}

fn probe_passes(probe: &Probe) -> bool {
    match probe {
        Probe::Http { port, path } => http_ok(*port, path),
        Probe::FileExists(path) => path.exists(),
        Probe::ExitSuccess => false,
    }
}

/// Whether `GET path` on a local port answers with a 2xx status.
pub fn http_ok(port: u16, path: &str) -> bool {
    let attempt = || -> std::io::Result<bool> {
        let mut stream = TcpStream::connect((Ipv4Addr::LOCALHOST, port))?;
        stream.set_read_timeout(Some(Duration::from_secs(2)))?;
        write!(stream, "GET {path} HTTP/1.0\r\nHost: 127.0.0.1\r\n\r\n")?;
        let mut head = [0; 12];
        stream.read_exact(&mut head)?;
        Ok(head.starts_with(b"HTTP/1.") && head[9] == b'2')
    };
    attempt().unwrap_or(false)
}

/// The last lines of a service log, for an error message.
fn tail(log: &Path) -> String {
    format!(
        "\n--- {} (last lines) ---\n{}",
        log.display(),
        process::log_tail(log, 30).join("\n")
    )
}

/// The `stack` subcommands.
#[derive(clap::Subcommand)]
pub enum StackCommand {
    /// Runs a command with this worktree's stack up and stops the stack afterwards.
    Run {
        /// Which services to start.
        #[arg(long, value_enum, default_value_t = Spec::Panel)]
        spec: Spec,
        /// The command's time budget in seconds.
        #[arg(long, default_value_t = 1800)]
        timeout: u64,
        /// The command and its arguments.
        #[arg(last = true, required = true)]
        command: Vec<String>,
    },
    /// Kills the processes of stacks whose supervisor was killed and releases their ports.
    Gc,
}

/// The compositions `stack run` can start.
#[derive(Clone, Copy, clap::ValueEnum)]
pub enum Spec {
    /// The broker, the identity stand in and every backend component.
    Backend,
    /// The backend plus the provisioned organization and its bound Realm host.
    Panel,
    /// The panel stack plus the game suite's engine binder and observer credentials.
    Game,
}

impl Spec {
    fn services(self) -> StackSpec {
        match self {
            Self::Backend => typewriter::backend(),
            Self::Panel => typewriter::panel(),
            Self::Game => typewriter::game(),
        }
    }
}

pub fn command(ctx: &Context, command: StackCommand) -> Result<()> {
    match command {
        StackCommand::Run {
            spec,
            timeout,
            command,
        } => {
            let status = run(
                ctx,
                &spec.services(),
                Duration::from_secs(timeout),
                |stack| {
                    let mut process = Command::new(&command[0]);
                    process.args(&command[1..]);
                    stack.run_command(&mut process)
                },
            )?;
            if !status.success() {
                bail!("{} exited with {status}", command.join(" "));
            }
            Ok(())
        }
        StackCommand::Gc => {
            let removed = gc(&Registry::machine())?;
            if removed.is_empty() {
                println!("no orphaned stacks");
            }
            for record in removed {
                println!(
                    "removed the stack of {} (ports {}, {} process groups)",
                    record.worktree.display(),
                    record.base,
                    record.groups.len()
                );
            }
            Ok(())
        }
    }
}

#[cfg(test)]
mod tests {
    use std::net::TcpListener;
    use std::os::unix::process::ExitStatusExt as _;

    use super::*;
    use crate::test_support::{
        TempRoot, answering, dead_pid, delegated_cgroup, fake_service, stack_record,
    };

    const MIB: u64 = 1024 * 1024;

    fake_service!(Held,);

    #[test]
    fn a_stack_inside_a_game_run_s_tree_holds_each_service_in_a_leaf_of_its_own() {
        let root = TempRoot::new();
        let cgroups = delegated_cgroup();
        let tree = Tree::create(cgroups.path(), "7", 16_384 * MIB, 64 * MIB).unwrap();
        // The kernel makes a leaf's process list; a plain folder needs it written first.
        let leaf = cgroups.path().join("run-7/stack/Held");
        fs::create_dir_all(&leaf).unwrap();
        fs::write(leaf.join("cgroup.procs"), "").unwrap();
        let ports = PortLease {
            base: 20000,
            record: root.path("registry/stack.json"),
        };
        stack_record(
            &root.dir("registry"),
            "stack",
            std::process::id(),
            Vec::new(),
        );
        let ctx = StackContext::new(&root.ctx, ports, Some(&tree));
        fs::create_dir_all(ctx.state().join("logs")).unwrap();
        let mut stack = Stack::register(&ctx).unwrap();

        stack.start(&Held, &ctx, &Built::default()).unwrap();

        assert_eq!(
            fs::read_to_string(leaf.join("memory.max")).unwrap(),
            (64 * MIB).to_string()
        );
        assert_eq!(fs::read_to_string(leaf.join("cgroup.procs")).unwrap(), "0");
    }

    #[test]
    fn gc_stops_what_a_killed_supervisor_left_and_keeps_live_stacks() {
        let dir = tempfile::tempdir().unwrap();
        let registry = Registry::at(dir.path());
        let mut orphan = Command::new("sleep")
            .arg("60")
            .process_group(0)
            .spawn()
            .unwrap();
        let orphaned = stack_record(dir.path(), "orphaned", dead_pid(), vec![orphan.id()]);
        let live = stack_record(dir.path(), "live", std::process::id(), Vec::new());

        let removed = gc(&registry).unwrap();

        assert_eq!(removed.len(), 1);
        assert_eq!(removed[0].worktree, orphaned.worktree);
        assert!(!orphaned.path.exists());
        assert!(live.path.exists());
        assert_eq!(orphan.wait().unwrap().signal(), Some(libc::SIGKILL));
    }

    #[test]
    fn an_http_service_is_ready_only_on_a_success_status() {
        assert!(probe_passes(&Probe::http(
            answering("204 No Content"),
            "/health"
        )));
        assert!(!probe_passes(&Probe::http(
            answering("503 Service Unavailable"),
            "/health"
        )));
    }

    #[test]
    fn an_http_service_that_does_not_listen_is_not_ready() {
        let port = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        assert!(!probe_passes(&Probe::http(port, "/health")));
    }

    #[test]
    fn a_file_service_is_ready_once_its_file_exists() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("ready");
        let probe = Probe::FileExists(file.clone());
        assert!(!probe_passes(&probe));
        fs::write(&file, "").unwrap();
        assert!(probe_passes(&probe));
    }
}
