//! Current projection refreshes owned by service registration.
//!
//! Binding changes request these reads after their transaction commits. Each refresh publishes
//! current state, which can include a later mutation. Service binding refresh publishes only a
//! bound organization; an unbound service learns that state through its binding query.

use otel_wasi::ResultWithSlug;
use wasmcloud_utils::{
    database::{RecordId, read_query},
    publication::{ProjectionRefresh, ProjectionRefresher, PublicationEffect},
    skir::base::service::v1::{
        organization::OrganizationServicesChanged, registration::ServiceBoundNotification,
        topology::OrganizationTopologyChanged,
    },
    skir_utils::RecordIdKeyIdentity,
    transport::{OrganizationScope, ServiceScope},
    transport_routes::{
        OrganizationServicesWatchRoute, OrganizationTopologyWatchRoute, ServiceBindingQueryRoute,
    },
};

use crate::utils::BoundOrganization;

pub struct ServiceProjectionRefresher;

impl ProjectionRefresher for ServiceProjectionRefresher {
    async fn refresh(&self, refresh: ProjectionRefresh) -> Result<(), otel_wasi::Error> {
        match refresh {
            ProjectionRefresh::Services { organization } => {
                let values = crate::watch::snapshot(&organization).await?;
                OrganizationServicesWatchRoute::delivery(&OrganizationScope::from_tokens(
                    organization.as_str(),
                )?)
                .publish(OrganizationServicesChanged::Replace(values))
                .await
            }
            ProjectionRefresh::Topology { organization } => {
                let value = crate::watch_topology::snapshot(&organization).await?;
                OrganizationTopologyWatchRoute::delivery(&OrganizationScope::from_tokens(
                    organization.as_str(),
                )?)
                .publish(OrganizationTopologyChanged::Replace(Box::new(value)))
                .await
            }
            ProjectionRefresh::ServiceBinding { service } => refresh_binding(service).await,
            ProjectionRefresh::DesiredExecution { service } => {
                crate::host_execution::publish_desired(&service).await
            }
        }
    }
}

/// Tells the hosts of `realm_services` which engines are attached to their Realms now. The service
/// `changed` learns its own assignment from its next session instead.
pub fn realm_engines(realm_services: Vec<RecordId>, changed: &str) -> Vec<PublicationEffect> {
    let changed = RecordId::new("service", changed);
    realm_services
        .into_iter()
        .filter(|service| *service != changed)
        .map(|service| PublicationEffect::Refresh(ProjectionRefresh::DesiredExecution { service }))
        .collect()
}

async fn refresh_binding(service: RecordId) -> Result<(), otel_wasi::Error> {
    let organization = read_query!("SELECT VALUE organization.* FROM ONLY $service")
        .bind("service", &service)
        .execute()
        .await
        .error_with_slug("service-binding-snapshot-query-failed")?
        .parse::<Option<BoundOrganization>>()
        .error_with_slug("service-binding-snapshot-parse-failed")?;
    if let Some(organization) = organization {
        let service_id = service.key.raw_identity()?;
        ServiceBindingQueryRoute::delivery(&ServiceScope::from_tokens(service_id)?)
            .publish(ServiceBoundNotification {
                organization_id: organization.id.key.raw_identity()?.to_owned(),
                organization_name: Some(organization.name),
                _unrecognized: None,
            })
            .await?;
    }
    Ok(())
}
