//! The Typewriter harness. Every command an agent, a developer or CI runs goes through here, so the
//! task graph, the build lock and the deploy steps are Rust instead of task wiring. devenv only
//! provides the tools these commands call.

mod branch;
mod cargo_build;
#[cfg(test)]
mod ci;
mod cluster;
mod components;
mod database;
mod deploy;
mod digest;
mod docs;
mod doctor;
mod e2e;
mod evidence;
mod focused;
mod generate;
mod gitops;
mod graph;
mod heavy;
mod hooks;
mod junit;
mod lock;
mod night;
mod panel;
mod process;
mod proof;
mod results;
mod review;
mod secrets;
mod services;
mod session;
mod shared_sources;
mod short_list;
mod skirout;
mod stack;
#[cfg(test)]
mod test_support;

use std::fs::File;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};

use anyhow::{Context as _, Result, bail};
use clap::Parser;
// The generated Skir types name their runtime as `crate::skir_client`.
#[allow(clippy::single_component_path_imports)]
use skir_client;

use crate::deploy::Cluster;
use crate::graph::Area;

#[derive(Parser)]
#[command(name = "xtask", about = "The Typewriter harness")]
enum Cli {
    /// Compare scheduling policies using local verification history.
    Queue,
    /// Runs the pull request gate, or the given areas of it.
    Check {
        areas: Vec<Area>,
        /// Prints the CI jobs and the areas each runs as JSON (the CI matrix).
        #[arg(long, conflicts_with = "print")]
        list: bool,
        /// With `--list`, prints the end to end suites instead of the areas, as JSON (the CI
        /// matrix of the end to end jobs).
        #[arg(long, requires = "list")]
        suites: bool,
        /// Prints each step's command instead of running it.
        #[arg(long)]
        print: bool,
        /// With `--list`, only the areas a change from this ref's merge base with HEAD to the
        /// working tree affects; empty when it touches only Markdown outside the documentation site.
        #[arg(long, requires = "list")]
        base: Option<String>,
        /// Runs every step, also one that already passed on this machine with the same files.
        #[arg(long)]
        rerun: bool,
    },
    /// Runs only the tests in the given files, with the sources they read brought up to date and under
    /// the heavy build lock: `cargo xtask test panel/test/a_test.dart services/sdk/x/src/test/kotlin/ATest.kt`.
    Test(focused::TestArgs),
    /// Says for every check the change affects whether it passed with the files as they are now.
    /// Fails unless all did. Needs no turn on the machine.
    Status {
        /// The ref the change is compared with, through its merge base with HEAD. Defaults to the
        /// base CI uses.
        #[arg(long)]
        base: Option<String>,
    },
    /// Runs the component test suite, or one fixture of it; `check components` runs it all.
    Components(components::ComponentTestArgs),
    /// Builds and pushes components and the database image, then restarts workloads.
    Deploy { cluster: Cluster },
    /// Creates the throwaway CI cluster the full tier deploys to.
    #[command(subcommand)]
    Cluster(cluster::ClusterCommand),
    /// Refreshes the sources needed by the given check areas. Omit the areas to refresh everything.
    Generate { areas: Vec<Area> },
    /// Runs an end to end suite against this worktree's stack and writes its `TestRun`.
    E2e(e2e::E2eArgs),
    /// Runs a command with this worktree's stack up, builds what the stacks build of their own, or
    /// removes stacks left behind.
    #[command(subcommand)]
    Stack(stack::StackCommand),
    /// Checks that the pinned tools are the ones on PATH, and says how to fix each problem.
    Doctor,
    /// Shows which secret profiles are satisfied, never a value.
    #[command(subcommand)]
    Secrets(secrets::SecretsCommand),
    /// The `quality` gate's project rules and the reviewer's investigation tools.
    Review(review::ReviewArgs),
    /// Records end to end runs and stages their public results for the nightly upload.
    #[command(subcommand)]
    Evidence(evidence::EvidenceCommand),
    /// Publishes and removes documentation previews; `check docs` checks the site.
    #[command(subcommand)]
    Docs(docs::DocsCommand),
    /// Runs a command xtask has no command for under the machine wide heavy build lock,
    /// for example `cargo xtask heavy -- flutter test test/foo_test.dart`.
    Heavy {
        #[arg(last = true, required = true)]
        command: Vec<String>,
    },
    /// Runs a git hook's rules; devenv registers the hooks that call this.
    #[command(subcommand)]
    Hook(hooks::HookCommand),
    /// Runs one native step of the check graph, which starts it in its own process group.
    #[command(hide = true)]
    Step {
        name: String,
        /// For the generate step: the generators to bring up to date, with those they build on.
        generators: Vec<String>,
    },
}

fn main() -> ExitCode {
    let context = Context::new();
    let result = match Cli::parse() {
        Cli::Check {
            areas,
            list,
            suites,
            print,
            base,
            rerun,
        } => {
            let steps = graph::select(&areas);
            if suites {
                match base {
                    Some(base) => review::changed_paths(&context, Some(&base))
                        .map(|paths| graph::list_suites(&graph::affected_suites(&paths))),
                    None => {
                        graph::list_suites(&graph::suites());
                        Ok(())
                    }
                }
            } else if list {
                match base {
                    Some(base) => review::changed_paths(&context, Some(&base))
                        .map(|paths| graph::list(&graph::affected(steps, &paths))),
                    None => {
                        graph::list(&steps);
                        Ok(())
                    }
                }
            } else if print {
                graph::advice(&context, &steps);
                graph::print(&context, &steps);
                Ok(())
            } else {
                graph::run(&context, &steps, graph::Reuse { rerun })
            }
        }
        Cli::Test(args) => focused::run(&context, &args),
        Cli::Status { base } => graph::status(&context, base.as_deref()),
        Cli::Components(args) => lock::HeavyLock::acquire("components")
            .and_then(|_lock| components::run(&context, &args, None)),
        Cli::Deploy { cluster } => deploy::deploy(&context, cluster),
        Cli::Cluster(command) => cluster::command(&context, command),
        Cli::Generate { areas } => graph::generate(&context, &areas),
        Cli::E2e(args) => e2e::run(&context, &args),
        Cli::Stack(command) => stack::command(&context, command),
        Cli::Queue => lock::study::report(),
        Cli::Doctor => doctor::doctor(&context),
        Cli::Secrets(command) => secrets::command(&context, command),
        Cli::Review(args) => review::run(&context, args),
        Cli::Evidence(command) => evidence::run(&context, command),
        Cli::Docs(command) => docs::run(&context, command),
        Cli::Hook(command) => hooks::run(&context, command),
        // The command's own exit code passes through.
        Cli::Heavy { command } => {
            return heavy::run(&context, &command).map_or_else(failed, ExitCode::from);
        }
        Cli::Step { name, generators } => graph::run_native(&context, &name, &generators),
    };
    result.map_or_else(failed, |()| ExitCode::SUCCESS)
}

fn failed(error: anyhow::Error) -> ExitCode {
    eprintln!("xtask: {error:#}");
    ExitCode::FAILURE
}

/// Where the repository is. Every path a command touches is resolved against `root`.
pub struct Context {
    pub root: PathBuf,
    /// The folder where the worktrees of this machine share what they generated and proved. Its
    /// contents can be deleted at any time. None in CI, whose jobs start on an empty machine.
    pub shared: Option<PathBuf>,
    /// The folder that keeps generated sources by the digest of their inputs: the machine's shared
    /// one, or the one `XTASK_SOURCES` names, which CI hands from job to job.
    pub sources: Option<PathBuf>,
    /// What precedes a build that can start a daemon ([`session::launcher`]).
    pub launcher: &'static [&'static str],
}

fn shared_folder() -> Option<PathBuf> {
    if std::env::var_os("CI").is_some() {
        return None;
    }
    let cache = std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .filter(|cache| cache.is_absolute())
        .or_else(|| Some(PathBuf::from(std::env::var_os("HOME")?).join(".cache")))?;
    Some(cache.join("typewriter"))
}

impl Context {
    fn new() -> Self {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .expect("xtask lives inside the repository")
            .to_path_buf();
        let shared = shared_folder();
        let sources = match std::env::var_os("XTASK_SOURCES") {
            Some(named) => Some(root.join(named)),
            None => shared.as_ref().map(|shared| shared.join("generated")),
        };
        Self {
            root,
            shared,
            sources,
            launcher: session::launcher(),
        }
    }

    /// `program` with `args`, run from `cwd` relative to the repository root.
    pub fn tool(&self, cwd: &str, program: &str, args: &[&str]) -> Command {
        let mut command = self.launch(program);
        command.args(args).current_dir(self.root.join(cwd));
        // `cargo xtask` is itself a `cargo run`; its package variables must not leak into the
        // Cargo invocations the harness starts.
        command.env_remove("CARGO_MANIFEST_DIR");
        command
    }

    /// `program`, apart from this session when it is Gradle, whose daemon every worktree shares.
    pub fn launch(&self, program: &str) -> Command {
        let gradle = Path::new(program)
            .file_name()
            .is_some_and(|name| name == "gradlew");
        match self.launcher {
            [first, rest @ ..] if gradle => {
                let mut command = Command::new(first);
                command.args(rest).arg(program);
                command
            }
            _ => Command::new(program),
        }
    }
}

/// Runs a command to completion with inherited output, failing on a nonzero exit.
pub trait CommandExt {
    fn run(&mut self) -> Result<()>;
    /// Captures standard output as text. Standard error is captured too unless the caller routes
    /// it elsewhere, and becomes part of the error on failure.
    fn output_text(&mut self) -> Result<String>;
    /// Sends standard error to `log` and closes standard input, or leaves both on the terminal.
    fn log_stderr(&mut self, log: Option<&File>) -> Result<&mut Self>;
    /// Sends standard output and standard error to `log`, or leaves them on the terminal.
    fn log_output(&mut self, log: Option<&File>) -> Result<&mut Self>;
}

impl CommandExt for Command {
    fn run(&mut self) -> Result<()> {
        let status = self
            .status()
            .with_context(|| format!("cannot start {}", display(self)))?;
        if !status.success() {
            bail!("{} failed with {status}", display(self));
        }
        Ok(())
    }

    fn output_text(&mut self) -> Result<String> {
        let output = self
            .output()
            .with_context(|| format!("cannot start {}", display(self)))?;
        if !output.status.success() {
            bail!(
                "{} failed with {}: {}",
                display(self),
                output.status,
                String::from_utf8_lossy(&output.stderr).trim()
            );
        }
        String::from_utf8(output.stdout)
            .with_context(|| format!("{} printed invalid UTF-8", display(self)))
    }

    fn log_stderr(&mut self, log: Option<&File>) -> Result<&mut Self> {
        if let Some(log) = log {
            self.stdin(Stdio::null()).stderr(log.try_clone()?);
        }
        Ok(self)
    }

    fn log_output(&mut self, log: Option<&File>) -> Result<&mut Self> {
        if let Some(log) = log {
            self.stdout(log.try_clone()?);
        }
        self.log_stderr(log)
    }
}

/// The value after this flag is a secret, which errors and logs show as `***`. A tool that reads a
/// secret only from its command line gets it through this long form.
const SECRET_FLAG: &str = "--password";

/// The command line as a person would type it, with secrets redacted.
pub fn display(command: &Command) -> String {
    let mut secret = false;
    std::iter::once(command.get_program())
        .chain(command.get_args())
        .map(|part| {
            let part = part.to_string_lossy();
            let shown = if secret {
                "***".to_owned()
            } else if part.starts_with(&format!("{SECRET_FLAG}=")) {
                format!("{SECRET_FLAG}=***")
            } else {
                part.into_owned()
            };
            secret = shown == SECRET_FLAG;
            shown
        })
        .collect::<Vec<_>>()
        .join(" ")
}

/// A temporary directory, removed on drop.
pub struct Scratch(pub PathBuf);

impl Scratch {
    pub fn new(purpose: &str) -> Result<Self> {
        let path =
            std::env::temp_dir().join(format!("typewriter-{purpose}-{}", std::process::id()));
        std::fs::create_dir_all(&path)
            .with_context(|| format!("cannot create {}", path.display()))?;
        Ok(Self(path))
    }
}

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::TempRoot;

    #[test]
    fn only_gradle_leaves_the_session() {
        let mut root = TempRoot::new();
        root.ctx.launcher = &["apart", "--"];
        let shown = |program| display(&root.ctx.tool(".", program, &["check"]));
        assert_eq!(shown("./gradlew"), "apart -- ./gradlew check");
        assert_eq!(shown("cargo"), "cargo check");
        root.ctx.launcher = &[];
        assert_eq!(
            display(&root.ctx.tool(".", "./gradlew", &["check"])),
            "./gradlew check"
        );
    }
}
