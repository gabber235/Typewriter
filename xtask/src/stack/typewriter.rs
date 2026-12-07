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

/// The panel stack plus what the game suite needs: a Realm host that also deploys the game modules'
/// extensions, an engine binder that binds each game Paper's loader as the Realm's Paper engine,
/// observer credentials the game requirements read the topology and the Realm's session keys with,
/// and author credentials they write and publish the Realm's content with.
pub fn game() -> StackSpec {
    backend()
        .with(Provision)
        .with(RealmHost::GAME)
        .with(BindRealmHost)
        .with(Observer)
        .with(Author)
        .with(BindEngines)
}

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

/// [`REALM_HOST_BUILD`] plus the extensions the game modules declare (`gamePaper {
/// typewriterExtensions.from(...) }`), installed before the host starts, so its first deployment
/// already holds them and no rollout runs during the suite.
pub static GAME_REALM_HOST_BUILD: Build<PathBuf> = Build {
    name: "the standalone Realm host with the game extensions",
    how: How::Gradle(|ctx| realm_host_build(ctx, &["installGameExtensions"])),
};

/// The Realm host's Gradle build: its loader, the artifacts its inbox starts with, and `extra`
/// tasks that publish into the same inbox.
fn realm_host_build(ctx: &crate::Context, extra: &[&str]) -> GradleBuild<PathBuf> {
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
    backend
        .with(Provision)
        .with(RealmHost::PANEL)
        .with(BindRealmHost)
}

/// The toxiproxy server the desktop panel's, the web panel's and the Realm host's NATS links go
/// through, so scenarios can cut each.
pub struct Toxiproxy;

impl Service for Toxiproxy {
    const ID: ServiceId = ServiceId("toxiproxy");
    // Peaked at 23 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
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
    // Peaked at 22 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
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
/// The collector's metrics file in `<state>/telemetry`.
pub const METRICS: &str = "metrics.jsonl";

/// An OpenTelemetry collector that writes every span of this stack run to
/// `<state>/telemetry/traces.jsonl` (OTLP JSON, one export request per line), so the panel's,
/// the backend's and the Realm's spans of one run sit in one file, joined by the trace context
/// the panel propagates. Every metric goes to `<state>/telemetry/metrics.jsonl` the same way, so
/// a game run reads the engines' handler times from it.
pub struct Collector;

impl Service for Collector {
    const ID: ServiceId = ServiceId("collector");
    // Peaked at 199 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 229;
    fn command(&self, ctx: &StackContext, _: &Built) -> Result<Command> {
        let telemetry = ctx.state().join("telemetry");
        fs::create_dir_all(&telemetry)
            .with_context(|| format!("cannot create {}", telemetry.display()))?;
        let config = ctx.state().join("collector.yaml");
        fs::write(&config, collector_config(ctx, &telemetry))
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
/// for the panel (with CORS, so the web panel can export too), traces and metrics to their files
/// in `telemetry`, logs dropped. The collector's own metrics are off; their default port collides
/// across worktree stacks.
fn collector_config(ctx: &StackContext, telemetry: &Path) -> String {
    let address = |port: &str| format!("127.0.0.1:{}", ctx.port(port));
    // A JSON string is a YAML string, quoted however the path looks.
    let traces = Value::String(telemetry.join(TRACES).display().to_string());
    let metrics = Value::String(telemetry.join(METRICS).display().to_string());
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
  file/metrics:
    path: {metrics}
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
      exporters: [file/metrics]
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
    // Peaked at 55 MiB in the full game suite on a 16 CPU machine and at 56 MiB in CI's demo run
    // (job 146387777368); CI's full run killed it at its former 64 MiB, so 64 MiB is the least it
    // took there.
    const MEMORY_MIB: u64 = 74;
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
    // Peaked at 12 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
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
    // Peaked at 307 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 354;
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
        // The host compiles each component on start, one after another; on CI runners that took
        // from 86 seconds to past two minutes.
        Duration::from_secs(300)
    }
}

/// The backend's public HTTP routes as clients reach them, with CORS for the web panel as the
/// CI cluster's ingress answers it; with them up, the backend is what clients connect to.
pub struct BackendRoutes;

impl Service for BackendRoutes {
    const ID: ServiceId = ServiceId("backend-routes");
    // Peaked at 12 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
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
    // A command that waits on the cluster; never measured.
    const MEMORY_MIB: u64 = 64;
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
    // Peaked at 12 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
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
    /// The game stack's Realm host, which also deploys the game modules' extensions.
    pub const GAME: RealmHost = RealmHost {
        build: &GAME_REALM_HOST_BUILD,
    };

    /// The share of its limit the Realm's heap may take, in percent; the rest is for what the JVM
    /// keeps beside its heap. Its heap ran its 1486 MiB peak at 798 MiB.
    const HEAP_PERCENT: u64 = 47;
}

/// The JVM flag that caps a heap at `percent` of a `limit_mib` limit, in whole MiB.
fn heap_flag(limit_mib: u64, percent: u64) -> String {
    format!("-Xmx{}m", limit_mib * percent / 100)
}

impl Service for RealmHost {
    const ID: ServiceId = ServiceId("realm");
    // Peaked at 1486 MiB in the full game suite on a 16 CPU machine, with room to spare; CI's demo
    // run (job 146387777368) took all of its former 1330 MiB.
    const MEMORY_MIB: u64 = 1_709;
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        if std::ptr::eq(self.build, &GAME_REALM_HOST_BUILD) {
            const { &[&GAME_REALM_HOST_BUILD] }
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
        let mut command = Command::new(built.get(self.build)?);
        command
            .arg(&work_dir)
            .current_dir(&work_dir)
            .env(
                "TYPEWRITER_CONFIG_FILE",
                ctx.state().join("realm.properties"),
            )
            // A heap that is a share of its limit, as each game part's is.
            .env("JAVA_OPTS", heap_flag(Self::MEMORY_MIB, Self::HEAP_PERCENT))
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
    // Peaked at 19 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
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

/// Binds the loader of each game Paper slot as the Paper engine of the stack's Realm, through the
/// real routes, the first time the slot's loader writes its registration token to
/// `<STACK_GAME_ENGINES>/<slot>/registration-token`. It names each slot's service
/// `game_paper_<slot>`, so the game requirements find their engine in the topology. It keeps
/// running for the slots whose Papers boot later.
pub struct BindEngines;

impl Service for BindEngines {
    const ID: ServiceId = ServiceId("bind-engines");
    // Peaked at 14 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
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
            .arg(game_engines_dir(ctx))
            .arg("--as-engine");
        Ok(command)
    }
    /// It signed the owner in and waits for the slots' tokens.
    fn ready(&self, ctx: &StackContext) -> Probe {
        Probe::FileExists(game_engines_dir(ctx).join("watching"))
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        out.values.insert(
            "STACK_GAME_ENGINES".into(),
            game_engines_dir(ctx).display().to_string(),
        );
        Ok(())
    }
}

/// Where each game Paper slot writes its registration token, one folder per slot.
fn game_engines_dir(ctx: &StackContext) -> PathBuf {
    ctx.state().join("game-engines")
}

/// Read only NATS credentials in the TYPEWRITER account for the game requirements: the owner's
/// topology snapshot request, and reads of the Realm's `sessions_<realm>` key value bucket.
pub struct Observer;

impl Service for Observer {
    const ID: ServiceId = ServiceId("observer");
    // Peaked at 11 MiB in CI's game runs.
    const MEMORY_MIB: u64 = 64;
    fn builds(&self) -> &'static [&'static dyn AnyBuild] {
        const { &[&STACK_BINARY] }
    }
    fn needs(&self) -> &'static [ServiceId] {
        &[BindRealmHost::ID]
    }
    fn command(&self, ctx: &StackContext, built: &Built) -> Result<Command> {
        let mut command = stack_binary(ctx, built, "observer")?;
        command.arg("--state").arg(ctx.state());
        Ok(command)
    }
    fn ready(&self, _: &StackContext) -> Probe {
        Probe::ExitSuccess
    }
    fn publish(&self, ctx: &StackContext, out: &mut Published) -> Result<()> {
        let observer = read_json(&ctx.state().join("observer.json"))?;
        out.values.extend([
            ("STACK_OBSERVER_CREDS".into(), field(&observer, "creds")?),
            ("STACK_OBSERVER_INBOX".into(), field(&observer, "inbox")?),
            (
                "STACK_OBSERVER_TOPOLOGY".into(),
                field(&observer, "topology")?,
            ),
        ]);
        Ok(())
    }
}

/// NATS credentials in the TYPEWRITER account for the game requirements to author with: the stack
/// owner's calls of the Realm routes that edit, commit and publish content and read what was
/// published.
pub struct Author;

impl Service for Author {
    const ID: ServiceId = ServiceId("author");
    // Mints credentials and exits, as `observer` does.
    const MEMORY_MIB: u64 = 64;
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
        ]);
        Ok(())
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
/// dependencies its suite shares, and returns it.
fn build_stack_binary(ctx: &Context) -> Result<PathBuf> {
    let build = CargoBuild::in_workspace(
        ctx,
        "typewriter-stack",
        Invocation::new(STACK_WORKSPACE, &["typewriter-stack"]),
        |target| vec![target.join(STACK_BINARY_IN_TARGET)],
    )?;
    let binary = build.target.join(STACK_BINARY_IN_TARGET);
    let built = build.run(ctx, &Environment::process(), None)?;
    say_reused(STACK_BINARY.name, &built);
    Ok(binary)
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
    fn the_collector_keeps_every_metric_of_the_run_in_the_metrics_file() {
        let root = TempRoot::new();
        let ctx = stack_context(&root);
        let telemetry = ctx.state().join("telemetry");

        let config = collector_config(&ctx, &telemetry);

        let metrics = Value::String(telemetry.join(METRICS).display().to_string());
        assert!(config.contains(&format!("  file/metrics:\n    path: {metrics}\n")));
        assert!(
            config.contains(
                "    metrics:\n      receivers: [otlp]\n      exporters: [file/metrics]\n"
            )
        );
    }

    #[test]
    fn the_realm_runs_with_a_heap_that_is_its_share_of_its_memory_limit() {
        let root = TempRoot::new();
        let ctx = stack_context(&root);
        let built = Built::of(&REALM_HOST_BUILD, root.path("loader-standalone"));

        let command = RealmHost::PANEL.command(&ctx, &built).unwrap();

        let java_opts = command
            .get_envs()
            .find(|(key, _)| *key == "JAVA_OPTS")
            .and_then(|(_, value)| value);
        // 47% of 1709 MiB.
        assert_eq!(java_opts, Some(std::ffi::OsStr::new("-Xmx803m")));
    }

    #[test]
    fn only_the_game_stack_deploys_the_game_modules_extensions_to_its_realm() {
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
        assert!(
            game_build(ctx.ctx)
                .tasks
                .contains(&"installGameExtensions".to_owned())
        );
        assert!(
            !panel_build(ctx.ctx)
                .tasks
                .contains(&"installGameExtensions".to_owned())
        );
    }

    #[test]
    fn the_organization_is_provisioned_after_the_worktree_backend_routes() {
        let order = ids(&panel().ordered().unwrap());
        let position = |id: &str| order.iter().position(|ordered| *ordered == id).unwrap();
        assert!(position("backend-routes") < position("provision"));
    }

    #[test]
    fn the_game_stack_attaches_its_engines_observer_and_author_to_the_bound_realm() {
        let order = ids(&game().ordered().unwrap());
        let position = |id: &str| order.iter().position(|ordered| *ordered == id).unwrap();
        assert!(position("bind-realm-host") < position("observer"));
        assert!(position("bind-realm-host") < position("author"));
        assert!(position("bind-realm-host") < position("bind-engines"));
    }

    #[test]
    fn the_realm_host_hands_on_where_it_keeps_the_artifacts_it_deployed() {
        let root = TempRoot::new();
        let ctx = stack_context(&root);
        let mut published = Published::default();

        RealmHost::GAME.publish(&ctx, &mut published).unwrap();

        assert_eq!(
            published.values.get("STACK_REALM_HOST_ARTIFACTS"),
            Some(
                &ctx.state()
                    .join("realm-host/artifacts")
                    .display()
                    .to_string()
            )
        );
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
