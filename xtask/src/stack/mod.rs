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
use clap::ValueEnum as _;
use serde::{Deserialize, Serialize};

use self::spec::{
    AnyBuild, Built, DynService, Generation, PortLease, Probe, Published, Registry, StackContext,
    StackSpec, memory_storage, worktree_key,
};
use crate::e2e::failures::StackEvidence;
use crate::lock::{E2eSlot, HeavyTurn};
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
    Ok(run_then(ctx, spec, timeout, inside, |_| Ok(()))?.0)
}

/// [`run`], then, once the stack has stopped and every exporter has flushed, copies every
/// service log and the collected spans into `keep` (cleared first), before another run of this
/// worktree can reset the stack state. The end to end suites call this for failure folders.
pub fn run_keeping_evidence<T>(
    ctx: &Context,
    spec: &StackSpec,
    timeout: Duration,
    keep: &Path,
    inside: impl FnOnce(&mut Stack) -> Result<T>,
) -> Result<(T, StackEvidence)> {
    run_then(ctx, spec, timeout, inside, |state| {
        StackEvidence::copy(state, keep)
    })
}

/// Runs `inside` with `spec` up, stops the stack, and runs `after` on the stack state while the
/// worktree's slot is still held.
fn run_then<T, U>(
    ctx: &Context,
    spec: &StackSpec,
    timeout: Duration,
    inside: impl FnOnce(&mut Stack) -> Result<T>,
    after: impl FnOnce(&Path) -> Result<U>,
) -> Result<(T, U)> {
    let order = spec.ordered()?;
    process::install_interrupt_handler();
    let _slot = E2eSlot::acquire(&ctx.root)?;
    let mut stack_ctx =
        StackContext::new(ctx, PortLease::acquire(&Registry::machine(), &ctx.root)?);
    reset_state(&stack_ctx.state(), &[Keep::BrokerKeys])?;
    let memory = spec.stores_in_memory().then(memory_storage).flatten();
    let mut stack = Stack::register(&mut stack_ctx, memory.as_deref())?;
    let builds = spec.builds();
    let generated = spec.generated();
    let built = if builds.is_empty() && generated.is_empty() {
        Built::default()
    } else {
        // One turn for every build and generator, so none takes the lock again.
        let _lock = HeavyTurn::acquire("stack: building")?;
        spec::build(
            ctx,
            &builds,
            Generation {
                // The Gradle build (the Realm host) compiles against the protocol's generated
                // sources too, and starts with the Cargo builds, so they are brought up to date
                // before any build starts; each Cargo build, which brings them up to date itself,
                // then finds them current. The other generators feed no build.
                before: Box::new(|| generate::step(ctx, None, &["protocol"])),
                beside: Box::new(|| generate::step(ctx, None, generated)),
            },
        )?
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
    stack.budget = timeout;
    let inside = inside(&mut stack)?;
    drop(stack);
    Ok((inside, after(&stack_ctx.state())?))
}

impl StackEvidence {
    /// Copies the service logs and the spans file of the stack `state` into `keep`.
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
        let collected = state.join("telemetry").join(typewriter::TRACES);
        if collected.exists() {
            fs::copy(&collected, &traces)
                .with_context(|| format!("cannot copy {}", collected.display()))?;
        }
        Ok(Self { logs, traces })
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
    /// How long its commands may run together, until [`Stack::renew_budget`].
    budget: Duration,
    /// When the budget ends, once the first command has started.
    deadline: Option<Instant>,
}

impl Stack {
    /// The stack of the lease `ctx` holds, with a folder of its own in `memory` when given one.
    fn register(ctx: &mut StackContext, memory: Option<&Path>) -> Result<Self> {
        let mut stack = Self {
            record: StackRecord::read(&ctx.ports.record)?,
            services: Vec::new(),
            logs: ctx.state().join("logs"),
            env: BTreeMap::new(),
            budget: Duration::MAX,
            deadline: None,
        };
        if let Some(memory) = memory {
            ctx.memory = Some(stack.record.claim_memory(memory)?);
        }
        Ok(stack)
    }

    /// Starts `service` and waits until its probe passes.
    fn start(&mut self, service: &dyn DynService, ctx: &StackContext, built: &Built) -> Result<()> {
        let id = service.id().0;
        let mut command = service.command(ctx, built)?;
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

    /// Gives the commands from here on the whole time budget again, counted from when the next one
    /// starts, so what ran before it and the work on its results take none of theirs.
    pub fn renew_budget(&mut self) {
        self.deadline = None;
    }

    /// Runs `command` against the stack, with the published values in its environment. It is
    /// stopped when the run's time budget ends, when the run is interrupted or when a stack
    /// service dies; whatever it left running is stopped when it exits.
    pub fn run_command(&mut self, command: &mut Command) -> Result<ExitStatus> {
        // From here rather than from when the stack is up: a suite first queues for the heavy
        // lock, and another worktree's build must not use up its time.
        if self.deadline.is_none() {
            self.deadline = Instant::now().checked_add(self.budget);
        }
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
        if let Err(error) = self.record.forget() {
            eprintln!("stack: {error:#}");
        }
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
    /// The run's folder in memory, if it has one.
    pub memory: Option<PathBuf>,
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

    /// Makes this run's own folder in `memory`. It is recorded first, so it is cleared however the
    /// run ends.
    pub(crate) fn claim_memory(&mut self, memory: &Path) -> Result<PathBuf> {
        let folder = memory.join(format!(
            "typewriter-stack-{}-{}",
            worktree_key(&self.worktree),
            self.owner
        ));
        self.memory = Some(folder.clone());
        self.write()?;
        fs::create_dir(&folder).with_context(|| format!("cannot create {}", folder.display()))?;
        Ok(folder)
    }

    /// Clears the run's folder in memory, then the record. The record stays while the folder does,
    /// so the worktree's next stack or `stack gc` clears it.
    pub(crate) fn forget(&self) -> Result<()> {
        if let Some(memory) = self.memory.as_ref().filter(|memory| memory.exists()) {
            fs::remove_dir_all(memory)
                .with_context(|| format!("cannot clear {}", memory.display()))?;
        }
        let _ = fs::remove_file(&self.path);
        Ok(())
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
            record.forget()?;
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
    /// Builds what every stack builds of its own (the stack binary and the backend components)
    /// without starting one. CI's end to end jobs reuse these finished builds, from a seeding run
    /// or, without a compiler cache, from jobs of their own run that each build one part.
    Build {
        /// Only these parts; all of them when none is named.
        #[arg(value_enum)]
        parts: Vec<Part>,
    },
    /// Kills the processes of stacks whose supervisor was killed and releases their ports.
    Gc,
}

/// What a stack builds of its own, besides its Gradle run.
#[derive(Clone, Copy, PartialEq, clap::ValueEnum)]
pub enum Part {
    /// The release wasm of every backend component.
    Components,
    /// The stack binary.
    Binary,
}

impl Part {
    fn build(self) -> &'static dyn AnyBuild {
        match self {
            Self::Components => &typewriter::COMPONENTS,
            Self::Binary => &typewriter::STACK_BINARY,
        }
    }
}

/// The builds of `parts`, or every build the stacks do on their own when none is named.
fn own_builds(parts: &[Part]) -> Vec<&'static dyn AnyBuild> {
    if parts.is_empty() {
        let specs: Vec<StackSpec> = Spec::value_variants()
            .iter()
            .map(|spec| spec.services())
            .collect();
        return spec::own_builds(&specs);
    }
    parts.iter().map(|part| part.build()).collect()
}

/// Builds `parts`, or everything the stacks build on their own when none is named, without starting
/// a stack.
pub fn build_own(ctx: &Context, parts: &[Part]) -> Result<()> {
    // Each Cargo build brings the protocol's sources it compiles against up to date.
    let _lock = HeavyTurn::acquire("stack: building")?;
    spec::build(
        ctx,
        &own_builds(parts),
        Generation {
            before: Box::new(|| Ok(())),
            beside: Box::new(|| Ok(())),
        },
    )?;
    Ok(())
}

/// The compositions `stack run` can start.
#[derive(Clone, Copy, clap::ValueEnum)]
pub enum Spec {
    /// The broker, the identity stand in and every backend component.
    Backend,
    /// The backend plus the provisioned organization and its bound Realm host.
    Panel,
    /// The panel stack plus the game suite's engine binder.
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
        StackCommand::Build { parts } => build_own(ctx, &parts),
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
    use crate::test_support::{TempRoot, answering, dead_pid, stack_record};

    /// CI builds each part on a runner of its own when no compiler cache exists, and a suite builds
    /// again what no part covers.
    #[test]
    fn the_parts_of_a_stack_build_cover_everything_stacks_build_of_their_own_once() {
        let names = |parts: &[Part]| -> Vec<_> {
            own_builds(parts).iter().map(|build| build.name()).collect()
        };
        assert_eq!(names(&[Part::Components]), [typewriter::COMPONENTS.name]);
        assert_eq!(names(&[Part::Binary]), [typewriter::STACK_BINARY.name]);

        let sorted = |mut names: Vec<&'static str>| {
            names.sort_unstable();
            names
        };
        let every_part: Vec<_> = Part::value_variants()
            .iter()
            .flat_map(|part| names(&[*part]))
            .collect();
        assert_eq!(sorted(every_part), sorted(names(&[])));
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
        let mut orphaned = stack_record(dir.path(), "orphaned", dead_pid(), vec![orphan.id()]);
        let mut live = stack_record(dir.path(), "live", std::process::id(), Vec::new());
        let memory = tempfile::tempdir().unwrap();
        let orphaned_memory = orphaned.claim_memory(memory.path()).unwrap();
        let live_memory = live.claim_memory(memory.path()).unwrap();

        let removed = gc(&registry).unwrap();

        assert_eq!(removed.len(), 1);
        assert_eq!(removed[0].worktree, orphaned.worktree);
        assert!(!orphaned.path.exists());
        assert!(!orphaned_memory.exists());
        assert!(live.path.exists());
        assert!(live_memory.exists());
        assert_eq!(orphan.wait().unwrap().signal(), Some(libc::SIGKILL));
    }

    #[test]
    fn a_stack_s_folder_in_memory_goes_when_it_stops_and_no_other_stack_has_the_same() {
        let root = TempRoot::new();
        let memory = tempfile::tempdir().unwrap();
        let other = stack_record(memory.path(), "other", std::process::id(), Vec::new())
            .claim_memory(memory.path())
            .unwrap();
        let registry = Registry::at(&root.path("registry"));
        let lease = PortLease::acquire(&registry, &root.ctx.root).unwrap();
        let mut ctx = StackContext::new(&root.ctx, lease);

        let stack = Stack::register(&mut ctx, Some(memory.path())).unwrap();
        let folder = ctx.memory.clone().unwrap();
        assert!(folder.starts_with(memory.path()));
        assert_ne!(folder, other);
        fs::write(folder.join("database"), "stored").unwrap();
        drop(stack);

        assert!(!folder.exists());
        assert!(other.exists());
    }

    /// A suite queues for the heavy turn with its stack up, behind builds of any length.
    #[test]
    fn a_stack_s_time_budget_starts_with_its_first_command() {
        let dir = tempfile::tempdir().unwrap();
        let mut stack = Stack {
            record: stack_record(dir.path(), "suite", std::process::id(), Vec::new()),
            services: Vec::new(),
            logs: dir.path().to_owned(),
            env: BTreeMap::new(),
            budget: Duration::from_secs(2),
            deadline: None,
        };
        std::thread::sleep(stack.budget);

        let first = stack.run_command(Command::new("sleep").arg("0.3"));
        let second = stack.run_command(Command::new("sleep").arg("60"));

        assert!(first.unwrap().success());
        assert_eq!(
            second.unwrap_err().to_string(),
            "the command ran out of its time budget"
        );
    }

    /// Between two drives of a suite their videos are cut, for longer than a drive may run.
    #[test]
    fn a_renewed_time_budget_starts_again_with_the_next_command() {
        let dir = tempfile::tempdir().unwrap();
        let mut stack = Stack {
            record: stack_record(dir.path(), "suite", std::process::id(), Vec::new()),
            services: Vec::new(),
            logs: dir.path().to_owned(),
            env: BTreeMap::new(),
            budget: Duration::from_secs(1),
            deadline: None,
        };

        let first = stack.run_command(Command::new("sleep").arg("0.1"));
        std::thread::sleep(stack.budget);
        stack.renew_budget();
        let second = stack.run_command(Command::new("sleep").arg("0.5"));

        assert!(first.unwrap().success());
        assert!(second.unwrap().success());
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
