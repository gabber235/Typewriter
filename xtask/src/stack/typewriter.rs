//! Typewriter's services, each one process, and the compositions suites start.
//!
//! The broker, identity stand in, fault control, backend host, provisioning and binding are
//! subcommands of the `typewriter-stack` binary in the component test workspace, so the wasm host
//! and its heavy dependencies stay out of xtask.
//!
//! The panel suites run on two targets with the same organization and Realm host on top: the
//! worktree's own backend ([`panel`]) or the one the CI cluster runs ([`ci_cluster_panel`]).

use std::collections::BTreeMap;
use std::fs;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Duration;

use anyhow::{Context as _, Result};
use serde_json::Value;

use super::client_configuration::{ClientConfiguration, FIXTURE_USERS};
use super::spec::{
    AnyBuild, BACKEND, Build, Built, GradleBuild, How, Probe, Published, Role, Service, ServiceId,
    StackContext, StackSpec, state_dir,
};
use crate::cargo_build::{CargoBuild, Invocation, Outcome};
use crate::cluster::CiCluster;
use crate::digest::Environment;
use crate::{Context, deploy};

/// The component test workspace the `typewriter-stack` binary lives in, and where in its target.
const STACK_WORKSPACE: &str = "backend/tests/component/Cargo.toml";
const STACK_BINARY_IN_TARGET: &str = "debug/typewriter-stack";
/// The span collector, the broker, the identity stand in, the faults links and every backend
/// component.
pub fn backend() -> StackSpec {
    StackSpec::default()
        .with(Collector)
        .with(Toxiproxy)
        .with(Faults)
        .with(Broker)
        .with(Identity)
        .with(Backend)
        .with(BackendRoutes)
}

/// The backend plus the provisioned organization and a standalone Realm host bound to it, for
/// the panel suites.
pub fn panel() -> StackSpec {
    with_realm(backend())
}

/// The panel stack, with a Realm host that also deploys the game extensions, plus what the game
/// suite needs: an engine binder that binds the game Paper's loader as the Realm's Paper engine,
/// and author credentials the game requirements write and publish the Realm's content with.
pub fn game() -> StackSpec {
    with_realm_host(backend(), RealmHost::GAME)
        .with(Author)
        .with(BindEngine)
        .storing_in_memory()
}

/// The panel stack, with a Realm host that also deploys the extension that checks the oldest
/// supported Paper, plus the binder that binds that Paper's loader as the Realm's Paper engine.
pub fn oldest_paper() -> StackSpec {
    with_realm_host(backend(), RealmHost::OLDEST_PAPER).with(BindEngine)
}

/// The Gradle property that puts the module of the oldest Paper's checks in the build; without it
/// no build, check or suite spends time on that module.
pub const OLDEST_PAPER_PROPERTY: (&str, &str) = ("typewriter.oldestPaper", "true");

/// The `typewriter-stack` binary most services run. It links the wasm host, so its dependencies
/// take minutes to compile; it is reused while nothing its last build read changed
/// ([`CargoBuild`]).
pub static STACK_BINARY: Build<PathBuf> = Build {
    name: "typewriter-stack",
    how: How::Own(build_stack_binary),
};

/// The release wasm artifact of every deployable backend component by its package, as `cargo
/// xtask deploy` builds them; reused while nothing their last build read changed ([`CargoBuild`]).
pub static COMPONENTS: Build<BTreeMap<String, PathBuf>> = Build {
    name: "the backend components",
    how: How::Own(build_components),
};

/// The standalone loader the Realm runs on, and the Realm and engine artifacts published into its
/// inbox.
pub static REALM_HOST_BUILD: Build<PathBuf> = Build {
    name: "the standalone Realm host",
    how: How::Gradle(|ctx| realm_host_build(ctx, &[])),
};

/// [`REALM_HOST_BUILD`] plus the test only extensions of the game suite (`installGameExtensions`),
/// published into the inbox before the host starts, so its first deployment already holds them.
pub static GAME_REALM_HOST_BUILD: Build<PathBuf> = Build {
    name: "the standalone Realm host with the game extensions",
    how: How::Gradle(|ctx| realm_host_build(ctx, &["installGameExtensions"])),
};

/// [`REALM_HOST_BUILD`] plus the test only extension that checks the oldest supported Paper.
pub static OLDEST_PAPER_REALM_HOST_BUILD: Build<PathBuf> = Build {
    name: "the standalone Realm host with the oldest Paper's checks",
    how: How::Gradle(|ctx| {
        let mut build = realm_host_build(ctx, &["installOldestPaperExtension"]);
        let (property, value) = OLDEST_PAPER_PROPERTY;
        build
            .properties
            .push((property.to_owned(), value.to_owned()));
        build
    }),
};

/// The Realm host's Gradle build: its loader, the artifacts its inbox starts with, and `extra`
/// tasks that publish into the same inbox.
fn realm_host_build(ctx: &Context, extra: &[&str]) -> GradleBuild<PathBuf> {
    let mut tasks = vec![
        format!("{REALM_HOST_PROJECT}:installDist"),
        "assembleDevelopmentArtifacts".to_owned(),
    ];
    tasks.extend(extra.iter().map(|task| (*task).to_owned()));
    GradleBuild {
        tasks,
        properties: vec![(
            "typewriterArtifactInbox".to_owned(),
            realm_host_dir(ctx)
                .join("artifacts/inbox")
                .display()
                .to_string(),
        )],
        artifacts: ctx.root.join(REALM_HOST_INSTALL),
    }
}

/// `ci`'s backend, which `cargo xtask deploy ci` released, plus the same organization and Realm
/// host [`panel`] adds, for the full suite.
pub fn ci_cluster_panel(ci: &CiCluster) -> StackSpec {
    with_realm(StackSpec::default().with(CiClusterBackend(ci.clone())))
}

fn with_realm(backend: StackSpec) -> StackSpec {
    with_realm_host(backend, RealmHost::PANEL)
}

fn with_realm_host(backend: StackSpec, host: RealmHost) -> StackSpec {
    backend.with(Provision).with(host).with(BindRealmHost)
}

/// The toxiproxy server the desktop panel's, the web panel's and the Realm host's NATS links go
/// through, so scenarios can cut each.
pub struct Toxiproxy;

impl Service for Toxiproxy {
    const ID: ServiceId = ServiceId("toxiproxy");
    fn command(&self, ctx: &StackContext, _: &Built) -> Result<Command> {
        let mut command = Command::new("toxiproxy-server");
        command
            .args(["-host", "127.0.0.1", "-port"])
            .arg(ctx.port("toxiproxy").to_string());
        Ok(command)
    }
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::http(ctx.port("toxiproxy"), "/version")
    }
}

/// Toxiproxy's API as scenarios call it, from the web panel's browser too; the CI cluster has
/// the same in front of its toxiproxy.
pub struct Faults;

impl Service for Faults {
    const ID: ServiceId = ServiceId("faults");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[Toxiproxy::ID]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        front(ctx, built, "faults", "toxiproxy")
    }
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::http(ctx.port("faults"), "/version")
    }
}

/// The collector's spans file in `<state>/telemetry`.
pub const TRACES: &str = "traces.jsonl";

/// An OpenTelemetry collector that writes every span of this stack run to
/// `<state>/telemetry/traces.jsonl` (OTLP JSON, one export request per line), so the panel's,
/// the backend's and the Realm's spans of one run sit in one file, joined by the trace context
/// the panel propagates.
pub struct Collector;

impl Service for Collector {
    const ID: ServiceId = ServiceId("collector");
    fn command(&self, ctx: &StackContext, _: &Built) -> Result<Command> {
        let telemetry = ctx.state().join("telemetry");
        fs::create_dir_all(&telemetry)
            .with_context(|| format!("cannot create {}", telemetry.display()))?;
        let config = ctx.state().join("collector.yaml");
        fs::write(&config, collector_config(ctx, &telemetry.join(TRACES)))
            .with_context(|| format!("cannot write {}", config.display()))?;
        let mut command = Command::new("otelcol-contrib");
        command.arg("--config").arg(config);
        Ok(command)
    }
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::http(ctx.port("collector-health"), "/")
    }
}

/// The collector's configuration: OTLP over gRPC for the backend and the Realm, OTLP over HTTP
/// for the panel (with CORS, so the web panel can export too), traces to `traces`, logs and
/// metrics dropped. The collector's own metrics are off; their default port collides across
/// worktree stacks.
fn collector_config(ctx: &StackContext, traces: &Path) -> String {
    let address = |port: &str| format!("127.0.0.1:{}", ctx.port(port));
    // A JSON string is a YAML string, quoted however the path looks.
    let traces = Value::String(traces.display().to_string());
    format!(
        r#"receivers:
  otlp:
    protocols:
      grpc:
        endpoint: {grpc}
      http:
        endpoint: {http}
        cors:
          allowed_origins: ["http://localhost:*", "http://127.0.0.1:*"]
exporters:
  file/traces:
    path: {traces}
  nop: {{}}
extensions:
  health_check:
    endpoint: {health}
service:
  extensions: [health_check]
  telemetry:
    metrics:
      level: none
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [file/traces]
    logs:
      receivers: [otlp]
      exporters: [nop]
    metrics:
      receivers: [otlp]
      exporters: [nop]
"#,
        grpc = address("collector-grpc"),
        http = address("collector-http"),
        health = address("collector-health"),
    )
}

/// NATS with the TYPEWRITER account, auth callout and sentinel installed, plus the account
/// service tests use.
pub struct Broker;

impl Service for Broker {
    const ID: ServiceId = ServiceId("broker");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "broker")?;
        command
            .arg("--state")
            .arg(ctx.state())
            .args(ctx.port_args(&["nats", "websocket", "accounts"]));
        Ok(command)
    }
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::http(ctx.port("accounts"), "/ready")
    }
}

/// The Authentik surface Typewriter calls (identity stand in).
pub struct Identity;

impl Service for Identity {
    const ID: ServiceId = ServiceId("identity");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "identity")?;
        command
            .arg("--users")
            .arg(ctx.root().join(FIXTURE_USERS))
            .args(ctx.port_args(&["identity"]));
        Ok(command)
    }
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::http(
            ctx.port("identity"),
            "/application/o/typewriter-panel/.well-known/openid-configuration",
        )
    }
}

/// Every deployable backend component in one wash host.
pub struct Backend;

impl Service for Backend {
    const ID: ServiceId = ServiceId("backend");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY, &COMPONENTS] }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[Collector::ID, Broker::ID, Identity::ID, Toxiproxy::ID]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "host")?;
        command
            .arg("--state")
            .arg(ctx.state())
            .args(["--http", &ctx.port("backend-http").to_string()])
            .args(ctx.port_args(&[
                "nats-proxy",
                "nats-web-proxy",
                "realm-nats-proxy",
                "websocket",
                "toxiproxy",
                "identity",
            ]));
        for (package, artifact) in built.get(&COMPONENTS)? {
            command
                .arg("--component")
                .arg(format!("{package}={}", artifact.display()));
        }
        // The wasmCloud host exports the components' spans over gRPC to the standard variable.
        command.env(
            "OTEL_EXPORTER_OTLP_ENDPOINT",
            ctx.url("http", "collector-grpc"),
        );
        Ok(command)
    }
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::FileExists(ctx.state().join("backend/ready"))
    }
    fn startup(&self) -> Duration {
        // The host compiles each component on start, one after another. With Cranelift
        // optimized (the component workspace's dev profile) that takes seconds; the limit leaves
        // room for a slow runner.
        Duration::from_secs(300)
    }
}

/// The backend's public HTTP routes as clients reach them, with CORS for the web panel as the
/// CI cluster's ingress answers it; with them up, the backend is what clients connect to.
pub struct BackendRoutes;

impl Service for BackendRoutes {
    const ID: ServiceId = ServiceId("backend-routes");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[Backend::ID]
    }
    fn provides(&self) -> &'static [Role] {
        &[BACKEND]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        front(ctx, built, "http", "backend-http")
    }
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::http(ctx.port("http"), "/auth/sentinel")
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        out.clients(ClientConfiguration::worktree(ctx));
        Ok(())
    }
}

/// `typewriter-stack front` from the port `listen` to the port `upstream`.
fn front(ctx: &StackContext, built: &Built, listen: &str, upstream: &str) -> Result<Command> {
    let mut command = stack_binary(ctx, built, "front")?;
    command.args([
        "--listen",
        &ctx.port(listen).to_string(),
        "--upstream",
        &ctx.port(upstream).to_string(),
    ]);
    Ok(command)
}

/// The backend the CI cluster runs, as the worktree's services reach it: its addresses and the
/// test users its overlay generated, whose passwords `publish` reads from the cluster. Ready once
/// the overlay has generated them.
pub struct CiClusterBackend(CiCluster);

/// Where the CI cluster's test users are written, in the fixture's format.
const CI_USERS: &str = "users.json";

impl Service for CiClusterBackend {
    const ID: ServiceId = ServiceId("ci-cluster");
    /// The organization and the Realm host start after it, as after the worktree's routes.
    fn provides(&self) -> &'static [Role] {
        &[BACKEND]
    }
    fn command(&self, ctx: &StackContext, _: &Built) -> Result<Command> {
        Ok(self.0.test_users_generated(ctx.ctx))
    }
    fn ready(&self, _: &StackContext) -> Probe {
        Probe::ExitSuccess
    }
    fn startup(&self) -> Duration {
        Duration::from_secs(600)
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        let users_file = ctx.state().join(CI_USERS);
        write_ci_users(
            &ctx.root().join(FIXTURE_USERS),
            &self.0.test_user_passwords(ctx.ctx)?,
            &users_file,
        )?;
        out.clients(ClientConfiguration::ci_cluster(
            ctx.ctx,
            &self.0.clients,
            users_file,
        )?);
        Ok(())
    }
}

/// Writes the fixture users with the password the CI cluster's password grant accepts for each:
/// the app password its overlay generated (`<username>.app-password`). The identity provider
/// assigns the subjects, so the fixture's are left out.
fn write_ci_users(fixture: &Path, passwords: &BTreeMap<String, String>, out: &Path) -> Result<()> {
    let mut users = read_json(fixture)?;
    for user in users
        .as_array_mut()
        .with_context(|| format!("{} is not a list", fixture.display()))?
    {
        let username = field(user, "username")?;
        let password = passwords
            .get(&format!("{username}.app-password"))
            .with_context(|| {
                format!(
                    "the CI cluster has no account for the fixture user {username}: the Secret \
                     `test_users` names in Infrastructure's platform/_ci/clients.json holds no \
                     {username}.app-password; add the user to Infrastructure \
                     platform/_ci/typewriter-test-users/secret.yaml"
                )
            })?;
        let user = user
            .as_object_mut()
            .with_context(|| format!("{username} is not an object"))?;
        user.insert("password".into(), Value::String(password.clone()));
        user.remove("subject");
    }
    fs::write(out, serde_json::to_string_pretty(&users)?)
        .with_context(|| format!("cannot write {}", out.display()))
}

/// The stack's organization, created by its owner through the real organization route.
pub struct Provision;

impl Service for Provision {
    const ID: ServiceId = ServiceId("provision");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn needs_roles(&self) -> &'static [Role] {
        &[BACKEND]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "provision")?;
        command.args(owner_args(ctx)?);
        Ok(command)
    }
    fn ready(&self, _: &StackContext) -> Probe {
        Probe::ExitSuccess
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        let provisioned = read_json(&ctx.state().join("provisioned.json"))?;
        out.values.extend([
            (
                "STACK_ORGANIZATION".into(),
                field(&provisioned, "organization")?,
            ),
            ("STACK_OWNER".into(), field(&provisioned, "owner")?),
        ]);
        Ok(())
    }
}

/// The standalone loader, the host the provisioned organization's Realm runs on, from `build`.
pub struct RealmHost {
    build: &'static Build<PathBuf>,
}

/// The Gradle project of the standalone loader, and where `installDist` puts it.
const REALM_HOST_PROJECT: &str = ":loader-standalone";
const REALM_HOST_INSTALL: &str =
    "services/runtime/loader/standalone/build/install/loader-standalone/bin/loader-standalone";

impl RealmHost {
    /// The panel stacks' Realm host.
    pub const PANEL: RealmHost = RealmHost {
        build: &REALM_HOST_BUILD,
    };
    /// The game stack's Realm host, which also deploys the game extensions.
    pub const GAME: RealmHost = RealmHost {
        build: &GAME_REALM_HOST_BUILD,
    };
    /// The Realm host of the oldest Paper's stack, which also deploys that Paper's checks.
    pub const OLDEST_PAPER: RealmHost = RealmHost {
        build: &OLDEST_PAPER_REALM_HOST_BUILD,
    };

    /// The JVM flag that caps the Realm's heap; it ran its 1156 MiB peak with a heap of 800 MiB.
    const HEAP: &str = "-Xmx798m";
}

impl Service for RealmHost {
    const ID: ServiceId = ServiceId("realm");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        if std::ptr::eq(self.build, &GAME_REALM_HOST_BUILD) {
            const { &[&GAME_REALM_HOST_BUILD] }
        } else if std::ptr::eq(self.build, &OLDEST_PAPER_REALM_HOST_BUILD) {
            const { &[&OLDEST_PAPER_REALM_HOST_BUILD] }
        } else {
            const { &[&REALM_HOST_BUILD] }
        }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[Provision::ID]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let work_dir = realm_host_dir(ctx.ctx);
        fs::create_dir_all(&work_dir)
            .with_context(|| format!("cannot create {}", work_dir.display()))?;
        if let Some(memory) = &ctx.memory {
            // What its runtimes store, the Realm's database among it; its artifacts stay on disk.
            let runtime = memory.join("realm-host");
            fs::create_dir(&runtime)
                .with_context(|| format!("cannot create {}", runtime.display()))?;
            symlink(&runtime, work_dir.join("runtime"))
                .with_context(|| format!("cannot link {}", runtime.display()))?;
        }
        let mut command = Command::new(built.get(self.build)?);
        command
            .arg(&work_dir)
            .current_dir(&work_dir)
            .env(
                "TYPEWRITER_CONFIG_FILE",
                ctx.state().join("realm.properties"),
            )
            // A capped heap, as each game part's is.
            .env("JAVA_OPTS", Self::HEAP)
            // Opts in to the token file `ready` waits for and `bind` reads.
            .env(
                "TYPEWRITER_REGISTRATION_TOKEN_FILE",
                work_dir.join("state/registration-token"),
            );
        Ok(command)
    }
    /// The loader is registered and waiting to be bound.
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::FileExists(realm_host_dir(ctx.ctx).join("state/registration-token"))
    }
    fn startup(&self) -> Duration {
        Duration::from_secs(180)
    }
    /// Where the host keeps the artifacts of its Realm's committed deployment, so the game
    /// requirements author with the catalog the Realm loads from them.
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        out.values.insert(
            "STACK_REALM_HOST_ARTIFACTS".into(),
            realm_host_dir(ctx.ctx)
                .join("artifacts")
                .display()
                .to_string(),
        );
        Ok(())
    }
}

/// Binds the standalone loader to the stack's organization through the real routes and assigns
/// it the organization's Realm; done when that Realm is active.
pub struct BindRealmHost;

impl Service for BindRealmHost {
    const ID: ServiceId = ServiceId("bind-realm-host");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[RealmHost::ID]
    }
    /// It reads the clients through [`owner_args`].
    fn needs_roles(&self) -> &'static [Role] {
        &[BACKEND]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "bind")?;
        command
            .args(owner_args(ctx)?)
            .arg("--work-dir")
            .arg(realm_host_dir(ctx.ctx));
        Ok(command)
    }
    fn ready(&self, _: &StackContext) -> Probe {
        Probe::ExitSuccess
    }
    fn startup(&self) -> Duration {
        Duration::from_secs(300)
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        let bound = read_json(&ctx.state().join("bound.json"))?;
        out.values.extend([
            ("STACK_SERVICE".into(), field(&bound, "service")?),
            ("STACK_HOST".into(), field(&bound, "host")?),
            ("STACK_REALM".into(), field(&bound, "realm")?),
        ]);
        Ok(())
    }
}

/// NATS credentials in the TYPEWRITER account for the game requirements to author with: the stack
/// owner's calls of the Realm routes that edit, commit and publish content and read what was
/// published (`typewriter-stack author`).
pub struct Author;

impl Service for Author {
    const ID: ServiceId = ServiceId("author");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[BindRealmHost::ID]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "author")?;
        command.arg("--state").arg(ctx.state());
        Ok(command)
    }
    fn ready(&self, _: &StackContext) -> Probe {
        Probe::ExitSuccess
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        let author = read_json(&ctx.state().join("author.json"))?;
        out.values.extend([
            ("STACK_AUTHOR_CREDS".into(), field(&author, "creds")?),
            ("STACK_AUTHOR_INBOX".into(), field(&author, "inbox")?),
            ("STACK_AUTHOR_USER".into(), field(&author, "user")?),
            (
                "STACK_AUTHOR_STORED_INBOX".into(),
                field(&author, "stored_inbox")?,
            ),
        ]);
        Ok(())
    }
}

/// Binds the game Paper's loader as the Paper engine of the stack's Realm, through the real routes,
/// once the loader writes its registration token to `<STACK_GAME_ENGINE>/registration-token`. It
/// names the service `game_paper` and writes `<STACK_GAME_ENGINE>/active` once the backend reports
/// the engine active, which the game Paper awaits before any player joins. It keeps running, since
/// the game's Paper boots once the stack is up.
pub struct BindEngine;

impl Service for BindEngine {
    const ID: ServiceId = ServiceId("bind-engine");
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[BindRealmHost::ID]
    }
    fn needs_roles(&self) -> &'static [Role] {
        &[BACKEND]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "bind")?;
        command
            .args(owner_args(ctx)?)
            .arg("--work-dir")
            .arg(game_engine_dir(ctx))
            .arg("--as-engine");
        Ok(command)
    }
    /// It signed the owner in and waits for the game Paper's token.
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::FileExists(game_engine_dir(ctx).join("watching"))
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        out.values.insert(
            "STACK_GAME_ENGINE".into(),
            game_engine_dir(ctx).display().to_string(),
        );
        out.values.insert(
            "STACK_GAME_RUNTIME".into(),
            game_runtime_dir(ctx).display().to_string(),
        );
        Ok(())
    }
}

/// Where the game Paper's loader writes its registration token, and the binder marks its engine
/// active.
fn game_engine_dir(ctx: &StackContext) -> PathBuf {
    ctx.state().join("game-engine")
}

/// Where the game Paper's loader keeps what its engine stores, such as the outbox: in the run's
/// memory if it has any.
fn game_runtime_dir(ctx: &StackContext) -> PathBuf {
    match &ctx.memory {
        Some(memory) => memory.join("game-paper"),
        None => game_engine_dir(ctx).join("runtime"),
    }
}

/// The work directory of the standalone Realm host, cleared with the rest of the run's state.
fn realm_host_dir(ctx: &Context) -> PathBuf {
    state_dir(ctx).join("realm-host")
}

/// What `provision` and `bind` need to sign the owner in, from the clients the backend
/// published: they connect the way the desktop panel does.
fn owner_args(ctx: &StackContext) -> Result<Vec<String>> {
    let clients = ctx.clients()?;
    Ok(vec![
        "--users".into(),
        clients.control.users_file.display().to_string(),
        "--state".into(),
        ctx.state().display().to_string(),
        "--identity".into(),
        clients.auth_base_url.clone(),
        "--api".into(),
        clients.api_base_url.clone(),
        "--nats".into(),
        clients.nats_desktop_url.clone(),
    ])
}

fn read_json(file: &Path) -> Result<Value> {
    serde_json::from_str(
        &fs::read_to_string(file).with_context(|| format!("cannot read {}", file.display()))?,
    )
    .with_context(|| format!("{} is not JSON", file.display()))
}

fn field(value: &Value, name: &str) -> Result<String> {
    value[name]
        .as_str()
        .map(str::to_owned)
        .with_context(|| format!("`{name}` is missing"))
}

/// `typewriter-stack <subcommand>`, from what [`STACK_BINARY`] built.
fn stack_binary(ctx: &StackContext, built: &Built, subcommand: &str) -> Result<Command> {
    let mut command = Command::new(built.get(&STACK_BINARY)?);
    command.arg(subcommand).current_dir(ctx.root());
    Ok(command)
}

/// Builds the `typewriter-stack` binary in the component test workspace's target, whose
/// dependencies its suite shares, and returns the copy the finished build keeps.
fn build_stack_binary(ctx: &Context) -> Result<PathBuf> {
    let build = CargoBuild::in_workspace(
        ctx,
        "typewriter-stack",
        Invocation::new(STACK_WORKSPACE, &["typewriter-stack"]),
        |target| vec![target.join(STACK_BINARY_IN_TARGET)],
    )?;
    let built = build.run(ctx, &Environment::process(), None)?;
    say_reused(STACK_BINARY.name, &built);
    build.finished(ctx, &build.target.join(STACK_BINARY_IN_TARGET))
}

/// Builds every deployable component, as `cargo xtask deploy` does, and returns each artifact by
/// its package.
fn build_components(ctx: &Context) -> Result<BTreeMap<String, PathBuf>> {
    let (artifacts, outcome) = deploy::build_deployable(ctx)?;
    say_reused(COMPONENTS.name, &outcome);
    Ok(artifacts)
}

/// Says when a build was reused, so a run's log shows which builds its caches saved.
fn say_reused(name: &str, outcome: &Outcome) {
    if *outcome == Outcome::Reused {
        eprintln!("stack: reused {name}, built from the same inputs");
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::{TempRoot, ci_cluster, ids, runs_build, stack_context};

    #[test]
    fn the_realm_runs_with_a_capped_heap() {
        let root = TempRoot::new();
        let ctx = stack_context(&root);
        let built = Built::of(&REALM_HOST_BUILD, root.path("loader-standalone"));

        let command = RealmHost::PANEL.command(&ctx, &built).unwrap();

        let java_opts = command
            .get_envs()
            .find(|(key, _)| *key == "JAVA_OPTS")
            .and_then(|(_, value)| value);
        assert_eq!(java_opts, Some(std::ffi::OsStr::new("-Xmx798m")));
    }

    #[test]
    fn only_the_game_stack_deploys_the_game_extensions_to_its_realm() {
        assert!(runs_build(&game(), &GAME_REALM_HOST_BUILD));
        assert!(!runs_build(&game(), &REALM_HOST_BUILD));
        assert!(!runs_build(&panel(), &GAME_REALM_HOST_BUILD));
        let root = TempRoot::new();
        let ctx = stack_context(&root);
        let How::Gradle(game_build) = GAME_REALM_HOST_BUILD.how else {
            panic!("the game Realm host is a Gradle build")
        };
        let How::Gradle(panel_build) = REALM_HOST_BUILD.how else {
            panic!("the Realm host is a Gradle build")
        };
        let installs = |tasks: Vec<String>| tasks.contains(&"installGameExtensions".to_owned());
        assert!(installs(game_build(ctx.ctx).tasks));
        assert!(!installs(panel_build(ctx.ctx).tasks));
    }

    #[test]
    fn only_the_oldest_paper_stack_brings_the_oldest_paper_module_into_its_build() {
        assert!(runs_build(&oldest_paper(), &OLDEST_PAPER_REALM_HOST_BUILD));
        assert!(!runs_build(&oldest_paper(), &REALM_HOST_BUILD));
        assert!(!runs_build(&oldest_paper(), &GAME_REALM_HOST_BUILD));
        let root = TempRoot::new();
        let ctx = stack_context(&root);
        let asks = |build: &Build<PathBuf>| {
            let How::Gradle(plan) = build.how else {
                panic!("the Realm host is a Gradle build")
            };
            let plan = plan(ctx.ctx);
            let (property, _) = OLDEST_PAPER_PROPERTY;
            (
                plan.properties.iter().any(|(key, _)| key == property),
                plan.tasks
                    .contains(&"installOldestPaperExtension".to_owned()),
            )
        };
        assert_eq!(asks(&OLDEST_PAPER_REALM_HOST_BUILD), (true, true));
        assert_eq!(asks(&GAME_REALM_HOST_BUILD), (false, false));
        assert_eq!(asks(&REALM_HOST_BUILD), (false, false));
    }

    #[test]
    fn only_the_game_stack_stores_in_memory() {
        assert!(game().stores_in_memory());
        for spec in [
            backend(),
            panel(),
            oldest_paper(),
            ci_cluster_panel(&ci_cluster()),
        ] {
            assert!(!spec.stores_in_memory());
        }
    }

    #[test]
    fn a_run_with_memory_keeps_what_the_realm_host_and_the_game_paper_store_there() {
        let root = TempRoot::new();
        let memory = tempfile::tempdir().unwrap();
        let mut ctx = stack_context(&root);
        ctx.memory = Some(memory.path().to_owned());
        let host = realm_host_dir(ctx.ctx);

        start_realm_host(&ctx);
        fs::create_dir_all(host.join("runtime/realm/state")).unwrap();
        fs::write(host.join("runtime/realm/state/database"), "stored").unwrap();

        assert!(
            memory
                .path()
                .join("realm-host/realm/state/database")
                .exists()
        );
        assert!(published_game_runtime(&ctx).starts_with(memory.path()));
    }

    #[test]
    fn a_run_without_memory_keeps_everything_in_the_stack_s_state() {
        let root = TempRoot::new();
        let ctx = stack_context(&root);

        start_realm_host(&ctx);

        assert!(!realm_host_dir(ctx.ctx).join("runtime").is_symlink());
        assert!(published_game_runtime(&ctx).starts_with(ctx.state()));
    }

    fn start_realm_host(ctx: &StackContext) {
        let built = Built::of(&GAME_REALM_HOST_BUILD, ctx.root().join("loader-standalone"));
        RealmHost::GAME.command(ctx, &built).unwrap();
    }

    fn published_game_runtime(ctx: &StackContext) -> PathBuf {
        let mut published = Published::default();
        BindEngine.publish(ctx, &mut published).unwrap();
        published.values["STACK_GAME_RUNTIME"].clone().into()
    }

    #[test]
    fn the_organization_is_provisioned_after_the_worktree_backend_routes() {
        let order = ids(&panel().ordered().unwrap());
        let position = |id: &str| order.iter().position(|ordered| *ordered == id).unwrap();
        assert!(position("backend-routes") < position("provision"));
    }

    #[test]
    fn the_game_stack_attaches_its_engine_and_author_to_the_bound_realm() {
        let order = ids(&game().ordered().unwrap());
        let position = |id: &str| order.iter().position(|ordered| *ordered == id).unwrap();
        assert!(position("bind-realm-host") < position("bind-engine"));
        assert!(position("bind-realm-host") < position("author"));
    }

    #[test]
    fn the_ci_target_builds_no_backend_components_of_its_own() {
        assert!(!runs_build(&ci_cluster_panel(&ci_cluster()), &COMPONENTS));
    }

    #[test]
    fn the_ci_target_provisions_after_the_ci_cluster_backend() {
        assert_eq!(
            ids(&ci_cluster_panel(&ci_cluster()).ordered().unwrap()),
            ["ci-cluster", "provision", "realm", "bind-realm-host"]
        );
    }

    #[test]
    fn ci_users_sign_in_with_their_generated_app_password_and_no_fixture_subject() {
        let dir = tempfile::tempdir().unwrap();
        let fixture = dir.path().join("fixture.json");
        let out = dir.path().join("users.json");
        fs::write(
            &fixture,
            r#"[{"username":"ada","password":"stack","subject":"user_ada","organizations":["acme"]}]"#,
        )
        .unwrap();
        let passwords = BTreeMap::from([
            ("ada.password".to_owned(), "form".to_owned()),
            ("ada.app-password".to_owned(), "grant".to_owned()),
        ]);

        write_ci_users(&fixture, &passwords, &out).unwrap();

        assert_eq!(
            read_json(&out).unwrap(),
            serde_json::json!([{"username":"ada","password":"grant","organizations":["acme"]}])
        );
    }

    #[test]
    fn a_fixture_user_the_ci_cluster_has_no_app_password_for_is_refused() {
        let dir = tempfile::tempdir().unwrap();
        let fixture = dir.path().join("fixture.json");
        fs::write(
            &fixture,
            r#"[{"username":"grace","password":"stack","subject":"user_grace","organizations":[]}]"#,
        )
        .unwrap();

        let error =
            write_ci_users(&fixture, &BTreeMap::new(), &dir.path().join("users.json")).unwrap_err();

        assert!(format!("{error:#}").contains("grace"), "{error:#}");
    }
}
