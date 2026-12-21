//! Binds hosts to the stack's organization the way an owner does by hand, through the owner's
//! panel session and the binder the component suite proves (`typewriter_component_test::binder`).
//!
//! The Realm host gets a hosted Realm, and `bind` exits once that Realm is active. With
//! `--as-engine`, `bind` serves the game suite's Paper instead: its loader writes its token to
//! `<work-dir>/registration-token` when Paper boots, and `bind` names that service `game_paper`,
//! attaches it to the stack's Realm as the Paper engine, and writes `<work-dir>/active` once the
//! backend reports that engine active, which the game pool awaits before any player joins. It keeps
//! running, since Paper boots only once the game suite starts, after the stack is up.

use std::path::{Path, PathBuf};
use std::time::Duration;

use anyhow::{Context as _, Result, bail};
use serde::{Deserialize, Serialize};
use typewriter_component_test::binder::{
    self, GameEngine, OwnerRoutes, configure, deadline, paper_engine, topology,
};
use wasmcloud_utils::SkirType;
use wasmcloud_utils::skir::base::service::v1::topology::{
    ChildRuntimeStatus, HostExecutionConfiguration, HostedRealmConfiguration,
};
use wasmcloud_utils::transport::RequestRoute;

use crate::provision::Provisioned;
use crate::session::{Session, StackEndpoints, record_token};

#[derive(clap::Args)]
pub struct BindArgs {
    #[command(flatten)]
    endpoints: StackEndpoints,
    /// The host's work directory, where it writes `state/registration-token`; with `--as-engine`,
    /// the folder the game Paper's loader writes its token to.
    #[arg(long = "work-dir")]
    work_dir: PathBuf,
    /// Binds the game Paper as the Paper engine of the stack's Realm, and keeps running.
    #[arg(long = "as-engine")]
    as_engine: bool,
}

/// How long the Realm host may take to write its token, be bound and advertise itself.
const REALM_HOST_WITHIN: Duration = Duration::from_secs(120);
const POLL: Duration = Duration::from_millis(500);

/// What `bind` bound, written to `bound.json` in the stack's state directory and printed.
#[derive(Deserialize, Serialize)]
struct Bound {
    organization: String,
    service: String,
    host: String,
    realm: String,
}

/// The Realm selected by the stack's completed binding.
pub(crate) fn bound_realm(state: &Path) -> Result<String> {
    let bound: Bound = serde_json::from_slice(&std::fs::read(state.join("bound.json"))?)?;
    Ok(bound.realm)
}

pub async fn run(args: BindArgs) -> Result<()> {
    if args.as_engine {
        return bind_engine(args).await;
    }
    let endpoints = args.endpoints;
    let provisioned = Provisioned::read(&endpoints)?;
    let owner = Owner::sign_in(&endpoints, &provisioned).await?;
    let host = deadline(
        "the Realm host to bind",
        REALM_HOST_WITHIN,
        binder::bind(&owner, &args.work_dir.join("state/registration-token")),
    )
    .await?;
    let change = configure(
        &owner,
        &host,
        HostExecutionConfiguration {
            realm: Some(HostedRealmConfiguration {
                primary_engine: paper_engine(),
                ..Default::default()
            }),
            ..Default::default()
        },
    )
    .await?;
    let realm = change
        .realm
        .context("ConfigureServiceHost assigned no Realm")?
        .realm_id;

    deadline(
        "the Realm to become active",
        Duration::from_secs(120),
        async {
            loop {
                let snapshot = topology(&owner).await?;
                let state = snapshot
                    .realms
                    .iter()
                    .find(|instance| instance.realm_id == realm)
                    .map(|instance| &instance.state);
                match state.map(|state| &state.status) {
                    Some(ChildRuntimeStatus::Active) => return Ok(()),
                    Some(ChildRuntimeStatus::Failed) => bail!(
                        "the Realm failed: {}",
                        state
                            .and_then(|state| state.message.clone())
                            .unwrap_or_default()
                    ),
                    _ => tokio::time::sleep(POLL).await,
                }
            }
        },
    )
    .await?;

    let bound = Bound {
        organization: provisioned.organization,
        service: record_token(&host.service_id)?.as_str().to_owned(),
        host: record_token(&host.host_id)?.as_str().to_owned(),
        realm: record_token(&realm)?.as_str().to_owned(),
    };
    let file = endpoints.state.join("bound.json");
    let text = serde_json::to_string_pretty(&bound)?;
    std::fs::write(&file, &text).with_context(|| format!("cannot write {}", file.display()))?;
    println!("{text}");
    Ok(())
}

/// Binds the game Paper once its loader asks to be bound and marks its engine active once the
/// backend reports it so, then waits until the stack stops.
async fn bind_engine(args: BindArgs) -> Result<()> {
    let endpoints = args.endpoints;
    let provisioned = Provisioned::read(&endpoints)?;
    // Signing in once before Paper boots proves the owner can bind it later.
    Owner::sign_in(&endpoints, &provisioned).await?;
    let engine = GameEngine {
        work_dir: args.work_dir.clone(),
    };
    engine.prepare()?;
    std::fs::write(args.work_dir.join("watching"), "")
        .context("cannot mark the engine binder as watching")?;
    let change = tokio::select! {
        _ = crate::shutdown_signal() => return Ok(()),
        served = engine.serve(|| Owner::sign_in(&endpoints, &provisioned)) => served?,
    };
    println!(
        "bound the game Paper: service {}, engine {:?}, active",
        change.host.service_id,
        change.engine.map(|engine| engine.engine_id.to_string())
    );
    crate::shutdown_signal().await;
    Ok(())
}

/// The stack's owner, signed in to its organization through the panel's gateway.
struct Owner {
    session: Session,
    scope: String,
}

impl Owner {
    async fn sign_in(endpoints: &StackEndpoints, provisioned: &Provisioned) -> Result<Self> {
        let owner = endpoints.owner()?;
        let session =
            Session::sign_in(endpoints, &owner, Some(&provisioned.organization_record())).await?;
        let scope = format!(
            "cloud.to.user.{}.organization.{}",
            session.user(),
            session.organization()?
        );
        Ok(Self { session, scope })
    }
}

impl OwnerRoutes for Owner {
    async fn request<R: RequestRoute>(
        &self,
        route: &str,
        request: &R::Request,
    ) -> Result<R::Response>
    where
        R::Request: SkirType + Sync,
        R::Response: SkirType + Send,
    {
        self.session
            .request::<R>(format!("{}.{route}", self.scope), request)
            .await
    }
}
