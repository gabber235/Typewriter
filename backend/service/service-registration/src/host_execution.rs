//! Reconciles host runtime observations with the desired topology.
//!
//! `handle_watch` is the runtime's read side. It returns the host's current desired assignment
//! and its `topology_revision.desired`. `handle_report` is the observation write side. It accepts
//! only that current revision, updates submitted child states, advances the applied revision only
//! when the same report supplies an active observation for every assigned child, and publishes
//! the resulting topology views. Previously stored active states do not complete a partial report.

use otel_wasi::{ResultWithSlug, wasi_error};
use serde::Deserialize;
use wasmcloud_utils::{
    database::{
        RecordId, TransactionOutcome, read_query,
        topology::{
            ChildRuntimeStateRecord, EngineInstanceViewRecord, RealmInstanceViewRecord,
            ServiceHostRecord,
        },
        transaction_query_file,
    },
    skir::base::service::v1::topology::{
        AttachedEngine, EngineRuntimeObservation, HostExecutionObservation,
        OrganizationTopologyChanged, RealmEngines, RealmRuntimeObservation,
        ReportHostExecutionRequest, ReportHostExecutionResponse,
        ReportHostExecutionResponse_StaleRevisionError, ReportHostExecutionResponse_Success,
        WatchHostExecutionRequest, WatchHostExecutionResponse, WatchHostExecutionResponse_Desired,
    },
    skir_utils::RecordIdKeyIdentity,
    skir_variant,
    transport::ServiceScope,
    transport_routes::HostExecutionWatchRoute,
};

#[derive(Debug, Deserialize)]
struct DesiredExecutionRecord {
    host: Option<ServiceHostRecord>,
    realm: Option<RealmInstanceViewRecord>,
    engine: Option<EngineInstanceViewRecord>,
    /// Absent when the host runs no Realm.
    engines_revision: Option<i64>,
    attached_engines: Vec<AttachedEngineRecord>,
}

#[derive(Debug, Deserialize)]
struct AttachedEngineRecord {
    engine_id: RecordId,
    service_id: RecordId,
    name: String,
}

/// Committed topology views of a host after its report was applied.
#[derive(Debug, Deserialize)]
struct UpdatedExecution {
    organization_id: RecordId,
    host: ServiceHostRecord,
    realm: Option<RealmInstanceViewRecord>,
    engine: Option<EngineInstanceViewRecord>,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "outcome", rename_all = "kebab-case")]
enum ReportExecutionOutcome {
    Updated(Box<UpdatedExecution>),
    StaleRevision,
    HostNotFound,
}

#[tracing::instrument(skip_all)]
/// Returns the current desired Realm and engine assignment for one host service.
///
/// The revision travels with the assignment so the runtime can report observations against the
/// same desired state. The query returns joined resource views, which preserves owner and Realm
/// context for the runtime without exposing database records directly. A Realm host also learns
/// every engine attached to its Realm, with the service that runs it.
pub async fn handle_watch(
    scope: ServiceScope,
    _request: WatchHostExecutionRequest,
) -> Result<WatchHostExecutionResponse, otel_wasi::Error> {
    let service = RecordId::new("service", scope.service.as_str());
    desired(&service)
        .await?
        .ok_or_else(|| wasi_error!("host-not-found", "host was not found for service"))
}

/// Tells the host of `service` what it should run now, when it has a host.
///
/// This reads after the change that caused it, so it can include a later one. Two of these can
/// arrive in the wrong order, which the receiver sees from the revisions they carry.
pub async fn publish_desired(service: &RecordId) -> Result<(), otel_wasi::Error> {
    let Some(desired) = desired(service).await? else {
        return Ok(());
    };
    HostExecutionWatchRoute::delivery(&ServiceScope::from_tokens(service.key.raw_identity()?)?)
        .publish(desired)
        .await
}

async fn desired(
    service: &RecordId,
) -> Result<Option<WatchHostExecutionResponse>, otel_wasi::Error> {
    let desired = read_query!("RETURN fn::service::desired_execution($service)")
        .bind("service", service)
        .execute()
        .await
        .error_with_slug("host-execution-watch-query-failed")?
        .parse::<DesiredExecutionRecord>()
        .error_with_slug("host-execution-watch-result-parse-failed")?;
    let Some(host) = desired.host else {
        return Ok(None);
    };
    let engines = desired
        .attached_engines
        .into_iter()
        .map(|engine| AttachedEngine {
            engine_id: engine.engine_id.into(),
            service_id: engine.service_id.into(),
            name: engine.name,
            ..Default::default()
        })
        .collect();
    Ok(Some(skir_variant!(WatchHostExecutionResponse::Desired {
        topology_revision: host.topology_revision.0.desired,
        realm: desired.realm.map(Into::into),
        engine: desired.engine.map(Into::into),
        realm_engines: desired.engines_revision.map(|revision| RealmEngines {
            revision,
            engines,
            ..Default::default()
        }),
    })))
}

#[tracing::instrument(skip_all)]
/// Applies runtime observations for the requested topology revision.
///
/// Reports for a different revision are rejected without changing child or host state. For the
/// current revision, only supplied child observations are written. The host becomes `active`
/// only when this report includes an active observation for every assigned child. Failed, rolled back, or drifted child
/// states determine the corresponding host status; otherwise it remains reconciling.
pub async fn handle_report(
    scope: ServiceScope,
    request: ReportHostExecutionRequest,
) -> Result<ReportHostExecutionResponse, otel_wasi::Error> {
    let service_id = scope.service;
    let realm_state = request
        .realm_state
        .as_ref()
        .map(ChildRuntimeStateRecord::try_from)
        .transpose()
        .map_err(|()| wasi_error!("realm-state-invalid", "Realm state is invalid"))?;
    let engine_state = request
        .engine_state
        .as_ref()
        .map(ChildRuntimeStateRecord::try_from)
        .transpose()
        .map_err(|()| wasi_error!("engine-state-invalid", "engine state is invalid"))?;
    let outcome = transaction_query_file!(
        ReportExecutionOutcome,
        "src/report_host_execution_transaction.surql",
    )
    .bind("service_id", RecordId::new("service", service_id.as_str()))
    .bind("topology_revision", request.topology_revision)
    .bind("realm_state", realm_state)
    .bind("engine_state", engine_state)
    .execute()
    .await
    .error_with_slug("host-execution-report-query-failed")?
    .decode()
    .map_err(|error| {
        wasi_error!(
            "host-execution-report-result-parse-failed",
            "host execution report result could not be decoded: {error:?}"
        )
    })?;
    let outcome = match outcome {
        TransactionOutcome::Committed(outcome) => outcome,
        TransactionOutcome::Rejected(error) => wasmcloud_utils::skir_domain_result!(
            ReportHostExecutionResponse,
            TransactionOutcome::Rejected(error)
        ),
    };
    Ok(match outcome {
        ReportExecutionOutcome::Updated(updated) => {
            publish_report(
                &updated.organization_id,
                &updated.host,
                updated.realm.as_ref(),
                updated.engine.as_ref(),
            )
            .await?;
            skir_variant!(ReportHostExecutionResponse::Success)
        }
        ReportExecutionOutcome::StaleRevision => {
            skir_variant!(ReportHostExecutionResponse::StaleRevisionError)
        }
        ReportExecutionOutcome::HostNotFound => {
            return Err(wasi_error!(
                "host-not-found",
                "host was not found for service"
            ));
        }
    })
}

/// Publishes one compound event after a committed runtime observation.
///
/// Configuration remains the owner of child membership. The report carries only the host read
/// model and the current state of all assigned children, including states retained when the
/// report omitted an observation.
async fn publish_report(
    organization_id: &RecordId,
    host: &ServiceHostRecord,
    realm: Option<&RealmInstanceViewRecord>,
    engine: Option<&EngineInstanceViewRecord>,
) -> Result<(), otel_wasi::Error> {
    let observation = HostExecutionObservation {
        host: host.clone().into(),
        realm: realm.map(|realm| RealmRuntimeObservation {
            realm_id: realm.id.clone().into(),
            state: realm.state.clone().into(),
            _unrecognized: None,
        }),
        engine: engine.map(|engine| EngineRuntimeObservation {
            engine_id: engine.id.clone().into(),
            state: engine.state.clone().into(),
            _unrecognized: None,
        }),
        _unrecognized: None,
    };
    let organization_id = organization_id.key.raw_identity()?;
    wasmcloud_utils::transport_routes::OrganizationTopologyWatchRoute::delivery(
        &wasmcloud_utils::transport::OrganizationScope::from_tokens(organization_id)?,
    )
    .publish(OrganizationTopologyChanged::ObservationsReported(Box::new(
        observation,
    )))
    .await
}
