//! Applies complete desired host execution configurations.
//!
//! The organization topology owner sends a configuration with the host's current `revision`.
//! The transaction validates the host and assignments, changes desired resources atomically, and
//! increments `topology_revision.desired` whenever the configuration is accepted. The returned
//! change is published to the organization topology watchers, the host execution watcher and the
//! hosts of the Realms that gained or lost an engine.
//! Runtime activation is separate and arrives through `host_execution::handle_report`.

use otel_wasi::ResultWithSlug;
use serde::Deserialize;
use wasmcloud_utils::{
    database::{
        RecordId,
        topology::{
            EngineInstanceViewRecord, EngineTargetRecord, RealmInstanceViewRecord,
            ServiceHostRecord,
        },
        transaction_query,
    },
    skir::base::service::v1::topology::{
        ConfigureServiceHostRequest, ConfigureServiceHostResponse,
        ConfigureServiceHostResponse_ConflictError,
        ConfigureServiceHostResponse_IncompatibleEngineError,
        ConfigureServiceHostResponse_InvalidConfigurationError,
        ConfigureServiceHostResponse_RealmNotFoundError, EngineRealmSelection,
        HostConfigurationChange, OrganizationTopologyChanged,
    },
    skir_transaction_outcome,
};

#[derive(Debug, Deserialize)]
#[serde(tag = "outcome", rename_all = "kebab-case")]
enum ConfigureTopologyOutcome {
    Configured {
        host: ServiceHostRecord,
        realm: Option<RealmInstanceViewRecord>,
        engine: Option<EngineInstanceViewRecord>,
        removed_realm: Option<RecordId>,
        removed_engine: Option<RecordId>,
        /// The services whose Realm gained or lost this host's engine.
        realm_services: Vec<RecordId>,
    },
    ConflictError {
        host: ServiceHostRecord,
        realm: Option<RealmInstanceViewRecord>,
        engine: Option<EngineInstanceViewRecord>,
    },
    InvalidConfigurationError {
        message: String,
    },
    IncompatibleEngineError {
        target: EngineTargetRecord,
    },
    RealmNotFoundError {
        realm_id: RecordId,
    },
}

#[tracing::instrument(skip_all)]
/// Validates and persists one complete host execution configuration.
///
/// `expected_revision` protects concurrent host edits. A successful response describes desired
/// resources, not runtime readiness. Invalid assignments and stale revisions return domain
/// responses without publishing a topology change. A stale request whose assignment is already
/// stored, as when a resend follows a send that landed, succeeds with the stored state and
/// publishes it again, so a resend delivers a change whose first publish failed.
pub async fn handle_configure(
    scope: wasmcloud_utils::transport::OrganizationActorScope,
    request: ConfigureServiceHostRequest,
) -> Result<ConfigureServiceHostResponse, otel_wasi::Error> {
    let actor_id = scope.user.as_str();
    let org_id = scope.organization.as_str();
    otel_wasi::main_attribute!(
        "actor.id" = actor_id.to_string(),
        "organization.id" = org_id.to_string(),
        "host.id" = request.host_id.to_string(),
        "host.expected_revision" = request.expected_revision,
    );

    wasmcloud_utils::validate_record_ids!(
        ConfigureServiceHostResponse,
        request.host_id,
        "service_host"
    );
    if let Some(engine) = &request.execution.primary_engine
        && let EngineRealmSelection::ExistingRealm(selection) = &engine.realm
    {
        wasmcloud_utils::validate_record_ids!(
            ConfigureServiceHostResponse,
            selection.realm_id,
            "realm_instance"
        );
    }
    let desired = match crate::host_configuration_input::HostConfigurationInput::try_from(
        request.execution,
    ) {
        Ok(value) => value,
        Err(error) => return Ok(error.into_configuration_response()),
    };

    let host_id = RecordId::from(&request.host_id);
    let organization_id = RecordId::new("organization", org_id);
    let outcome = transaction_query!(
        ConfigureTopologyOutcome,
        r#"
        BEGIN TRANSACTION;

        RETURN fn::service::configure_host(
            $host,
            $organization,
            $expected_revision,
            $desired
        );

        COMMIT TRANSACTION;
        "#,
    )
    .bind("host", host_id)
    .bind("organization", organization_id)
    .bind("expected_revision", request.expected_revision)
    .bind("desired", desired)
    .execute()
    .await
    .error_with_slug("service-host-configure-query-failed")?
    .decode()
    .error_with_slug("service-host-configure-result-parse-failed")?;

    let outcome = wasmcloud_utils::skir_domain_result!(ConfigureServiceHostResponse, outcome);
    let (change, realm_services) = skir_transaction_outcome!(
        ConfigureServiceHostResponse,
        outcome,
        success ConfigureTopologyOutcome::Configured {
            host,
            realm,
            engine,
            removed_realm,
            removed_engine,
            realm_services,
        } => (HostConfigurationChange {
            host: host.into(),
            realm: realm.map(Into::into),
            engine: engine.map(Into::into),
            removed_resources: [removed_engine, removed_realm]
                .into_iter().flatten().map(Into::into).collect(),
            ..Default::default()
        }, realm_services),
        errors {
            ConfigureTopologyOutcome::ConflictError { host, realm, engine } => {
                actual: HostConfigurationChange {
                    host: host.into(), realm: realm.map(Into::into), engine: engine.map(Into::into), removed_resources: Vec::new(), ..Default::default()
                }
            },
            ConfigureTopologyOutcome::InvalidConfigurationError { message } => {
                message
            },
            ConfigureTopologyOutcome::IncompatibleEngineError { target } => {
                target: target.into()
            },
            ConfigureTopologyOutcome::RealmNotFoundError { realm_id } => {
                realm_id: realm_id.into()
            },
        }
    );

    publish_configuration(org_id, &change, realm_services).await?;
    Ok(ConfigureServiceHostResponse::Success(Box::new(change)))
}

/// Publishes the committed configuration to every topology consumer.
///
/// The organization event carries the complete change, including removed resources. The host
/// event carries only the desired assignment and its new desired topology revision, which is the
/// revision the runtime must later report. The hosts of `realm_services` learn which engines are
/// attached to their Realms now, while their own topology revision stays the same.
async fn publish_configuration(
    organization_id: &str,
    change: &HostConfigurationChange,
    realm_services: Vec<RecordId>,
) -> Result<(), otel_wasi::Error> {
    wasmcloud_utils::transport_routes::OrganizationTopologyWatchRoute::delivery(
        &wasmcloud_utils::transport::OrganizationScope::from_tokens(organization_id)?,
    )
    .publish(OrganizationTopologyChanged::ConfigurationChanged(Box::new(
        change.clone(),
    )))
    .await?;
    let configured = RecordId::from(&change.host.service_id);
    crate::host_execution::publish_desired(&configured).await?;
    for service in realm_services {
        if service != configured {
            crate::host_execution::publish_desired(&service).await?;
        }
    }
    Ok(())
}
