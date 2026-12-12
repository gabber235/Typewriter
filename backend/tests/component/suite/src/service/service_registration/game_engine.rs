//! The stack's engine binder (`typewriter-stack bind --as-engine`) against service registration:
//! the game Paper's loader writes its pending token into the binder's folder, and the binder binds
//! that service, names it `game_paper`, attaches its host to the Realm as the Paper engine, and
//! marks it active once the engine reports active. The cases play the loader: they write the
//! token, register the host once bound and report its engine once configured.

use std::time::Duration;

use typewriter_component_test::{
    binder::{MemberRoutes, ScratchEngine, expect_game_engine, paper_engine},
    prelude::*,
    service::{
        register_once_bound, report_engine_once_configured, seed_realm_host,
        seed_registration_lease,
    },
};
use wasmcloud_utils::skir::base::service::v1::registration::{
    BindServiceRequest, BindServiceResponse,
};
use wasmcloud_utils::skir::base::service::v1::topology::{
    ChildRuntimeStatus, OrganizationTopologyChanged,
};

use super::ServiceRegistration;

/// The engine the game Paper's loader advertises.
const PAPER: &str = "typewritermc:paper";
/// The game Paper's service.
const GAME_PAPER: &str = "paper";
/// How long the game Paper's registration lease has left.
const LEASE: Duration = Duration::from_secs(300);
/// How long a case lets its binder and loader run.
const PATIENCE: Duration = Duration::from_secs(30);

#[component_test(ServiceRegistration)]
async fn the_game_paper_binds_as_the_realms_engine_and_is_marked_active_once_its_engine_reports_active(
    context: &mut TestContext<ServiceRegistration>,
) -> TestResult {
    let realm = seed_realm_host(context, &acme(), ada(), "realm", paper_engine()).await?;
    seed_registration_lease(context, GAME_PAPER, "GAMEAAAAAA", LEASE).await?;
    let engine = ScratchEngine::new()?;
    engine.write_token("GAMEAAAAAA")?;
    expect_game_engine(context, &acme(), GAME_PAPER)?;
    context.expect_publish(
        to_organization(&acme(), "topology.watch"),
        |event: &OrganizationTopologyChanged| {
            matches!(event, OrganizationTopologyChanged::ObservationsReported(observation)
                if observation.engine.as_ref().is_some_and(|engine| engine.state.status == ChildRuntimeStatus::Active))
        },
    )?;
    let loader = async {
        register_once_bound(context, GAME_PAPER, &[PAPER], PATIENCE).await?;
        // The binder waits for the report: it has not marked the engine active before.
        tokio::time::sleep(Duration::from_secs(2)).await;
        let marked_early = engine.0.active_file().exists();
        report_engine_once_configured(context, GAME_PAPER, ChildRuntimeStatus::Active, PATIENCE)
            .await?;
        Ok::<_, anyhow::Error>(marked_early)
    };

    let (bound, loader) = tokio::join!(
        tokio::time::timeout(
            PATIENCE,
            engine.0.serve(|| async {
                Ok(MemberRoutes {
                    context: &*context,
                    user: ada(),
                    organization: acme(),
                })
            })
        ),
        loader,
    );

    assert!(
        !loader?,
        "the binder marked the engine active before it reported active"
    );
    let change = bound??;
    assert!(engine.0.active_file().exists());
    assert_eq!(
        change.host.service_id,
        skir_record_id("service", GAME_PAPER)
    );
    let attached = change
        .engine
        .expect("the game Paper was attached as an engine");
    assert_eq!(attached.realm.realm_id, realm);
    assert_eq!(attached.target.engine_id, PAPER);
    assert_eq!(
        context
            .database()?
            .query_json("SELECT VALUE name FROM ONLY service:paper")
            .await?,
        serde_json::json!("game_paper")
    );
    Ok(())
}

#[component_test(ServiceRegistration)]
async fn a_game_paper_whose_token_is_bound_already_waits_for_its_next_token(
    context: &mut TestContext<ServiceRegistration>,
) -> TestResult {
    seed_realm_host(context, &acme(), ada(), "realm", paper_engine()).await?;
    seed_registration_lease(context, "earlier", "EARLIERAAA", LEASE).await?;
    let reply: BindServiceResponse = context
        .arrange(
            from_member(ada(), &acme(), "services.bind"),
            &BindServiceRequest {
                registration_token: "EARLIERAAA".into(),
                ..Default::default()
            },
        )
        .await?;
    assert!(
        matches!(reply, BindServiceResponse::Success(_)),
        "{reply:?}"
    );
    let engine = ScratchEngine::new()?;
    engine.write_token("EARLIERAAA")?;
    expect_game_engine(context, &acme(), GAME_PAPER)?;
    context.expect_publish(
        to_organization(&acme(), "topology.watch"),
        |_: &OrganizationTopologyChanged| true,
    )?;
    let loader = async {
        // Long enough for the binder to try the bound token first.
        tokio::time::sleep(Duration::from_secs(2)).await;
        seed_registration_lease(context, GAME_PAPER, "NEXTAAAAAA", LEASE).await?;
        engine.write_token("NEXTAAAAAA")?;
        register_once_bound(context, GAME_PAPER, &[PAPER], PATIENCE).await?;
        report_engine_once_configured(context, GAME_PAPER, ChildRuntimeStatus::Active, PATIENCE)
            .await
    };

    let (bound, loader) = tokio::join!(
        tokio::time::timeout(
            PATIENCE,
            engine.0.serve(|| async {
                Ok(MemberRoutes {
                    context: &*context,
                    user: ada(),
                    organization: acme(),
                })
            })
        ),
        loader,
    );

    loader?;
    assert_eq!(
        bound??.host.service_id,
        skir_record_id("service", GAME_PAPER)
    );
    assert_eq!(
        context
            .database()?
            .query_json("SELECT VALUE name FROM service WHERE id IN [service:earlier, service:paper] ORDER BY name")
            .await?,
        serde_json::json!(["earlier", "game_paper"])
    );
    Ok(())
}

#[component_test(ServiceRegistration)]
async fn a_game_paper_whose_engine_fails_stops_the_binder_naming_why(
    context: &mut TestContext<ServiceRegistration>,
) -> TestResult {
    seed_realm_host(context, &acme(), ada(), "realm", paper_engine()).await?;
    seed_registration_lease(context, GAME_PAPER, "GAMEAAAAAA", LEASE).await?;
    let engine = ScratchEngine::new()?;
    engine.write_token("GAMEAAAAAA")?;
    expect_game_engine(context, &acme(), GAME_PAPER)?;
    context.expect_publish(
        to_organization(&acme(), "topology.watch"),
        |_: &OrganizationTopologyChanged| true,
    )?;
    let loader = async {
        register_once_bound(context, GAME_PAPER, &[PAPER], PATIENCE).await?;
        report_engine_once_configured(context, GAME_PAPER, ChildRuntimeStatus::Failed, PATIENCE)
            .await
    };

    let (bound, loader) = tokio::join!(
        tokio::time::timeout(
            PATIENCE,
            engine.0.serve(|| async {
                Ok(MemberRoutes {
                    context: &*context,
                    user: ada(),
                    organization: acme(),
                })
            })
        ),
        loader,
    );

    loader?;
    let failure = bound?.expect_err("a failed engine is never marked active");
    assert!(
        failure
            .to_string()
            .contains("the game Paper's engine failed"),
        "{failure:#}"
    );
    assert!(!engine.0.active_file().exists());
    Ok(())
}
