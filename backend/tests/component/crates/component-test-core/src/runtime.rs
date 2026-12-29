use std::{
    collections::{HashMap, HashSet, VecDeque},
    marker::PhantomData,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::Arc,
    time::Duration,
};

use anyhow::{Context, Result, bail};
use bytes::Bytes;
use wash_runtime::{
    engine::Engine,
    host::{
        Host, HostApi, HostBuilder,
        http::{DynamicRouter, Ingress},
    },
    plugin::{
        HostPlugin, PluginBindingSet, PluginBindings, WorkloadConfigPolicy,
        wasi_config::DynamicConfig,
        wasi_otel::{WasiOtel, WasiOtelConfig},
    },
    types::{
        Component, LocalResources, Workload, WorkloadStartRequest, WorkloadState,
        WorkloadStopRequest,
    },
    wit::{Config, WitInterface},
};

use component_test_model::{ComponentBuild, ComponentRole};

use crate::{
    FixtureDeclaration, MessagingMock, TestContext,
    builder::{FixtureBuilder, ProvisionContext},
    manifest::Artifact,
    outgoing::DispatchOutgoingHandler,
    telemetry::TelemetryCapture,
};

pub(crate) struct RunningFixture<F> {
    pub host: Arc<Host>,
    /// One workload per component, as the cluster deploys them.
    pub workload_ids: Vec<String>,
    pub http: Option<(SocketAddr, String)>,
    pub messaging: Option<crate::nats::NatsDriver>,
    pub messaging_mock: Option<MessagingMock>,
    marker: PhantomData<F>,
}

fn merge_interface(interfaces: &mut Vec<WitInterface>, interface: WitInterface) -> Result<()> {
    if let Some(existing) = interfaces
        .iter_mut()
        .find(|item| item.instance() == interface.instance())
    {
        for (key, value) in &interface.config {
            if existing
                .config
                .get_value(key)
                .is_some_and(|old| old != value)
            {
                bail!(
                    "conflicting interface config for `{}` key `{key}`",
                    interface.instance()
                );
            }
        }
        existing.merge(&interface);
        return Ok(());
    }
    interfaces.push(interface);
    Ok(())
}

pub(crate) async fn start<F: FixtureDeclaration>(
    engine: Engine,
    builder: &mut FixtureBuilder<F>,
    artifacts: &HashMap<String, Artifact>,
    provision: ProvisionContext,
    telemetry: TelemetryCapture,
) -> Result<RunningFixture<F>> {
    for (name, config) in provision.components {
        builder.components.insert(name, config);
    }
    builder.plugins.extend(provision.plugins);
    for interface in provision.interfaces {
        merge_interface(&mut builder.interfaces, interface)?;
    }
    let otel = WasiOtel::new(
        WasiOtelConfig::builder()
            .span_processor_factory(Arc::new(telemetry))
            .build(),
    );
    let mut plugins: Vec<Arc<dyn HostPlugin>> =
        vec![Arc::new(DynamicConfig::default()), Arc::new(otel)];
    plugins.append(&mut builder.plugins);
    let fixture_id = uuid::Uuid::new_v4().to_string();
    let workload_id = |target: &str| format!("{fixture_id}-{target}");
    let mut http = None;
    let mut server = None;
    if builder.http_host.is_some() || !builder.mock_handles.is_empty() {
        let value = Arc::new(
            Ingress::builder(
                DynamicRouter::default(),
                SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0),
            )
            .outgoing_handler(DispatchOutgoingHandler::new(Arc::new(
                builder.http_mocks.clone(),
            )))
            .build()
            .await
            .context("binding HTTP server")?,
        );
        if let Some(host) = &builder.http_host {
            http = Some((value.addr(), host.clone()));
        }
        server = Some(value);
    }
    let mut messaging = None;
    let mut plugin_bindings = PluginBindings::new();
    if builder.messaging {
        let driver = {
            let subscribers = F::DESCRIPTOR
                .components()
                .filter(|component| {
                    !builder.components[component.package]
                        .subscriptions
                        .is_empty()
                })
                .map(|component| workload_id(component.target))
                .collect();
            crate::nats::NatsDriver::start(subscribers, &builder.streams).await?
        };
        plugins.push(driver.plugin.clone());
        plugin_bindings = plugin_bindings.with_plugin(
            PluginBindingSet::new("wasmcloud-nats")
                .with_workload_config(WorkloadConfigPolicy::Deny)
                .with_base(Config::from([
                    ("servers", driver.account.endpoint().to_owned()),
                    ("jwt", driver.credentials.jwt().to_owned()),
                    ("nkey-seed", driver.credentials.seed().to_owned()),
                    ("subject-allow", ">".into()),
                    (
                        "stream-allow",
                        builder
                            .streams
                            .iter()
                            .map(|stream| stream.name.as_str())
                            .collect::<Vec<_>>()
                            .join(","),
                    ),
                ])),
        );
        messaging = Some(driver);
    }
    let mut ids = HashSet::new();
    for plugin in &plugins {
        if !ids.insert(plugin.id()) {
            bail!("duplicate host plugin id `{}`", plugin.id());
        }
    }
    let mut host_builder = HostBuilder::new()
        .with_engine(engine)
        .with_plugin_bindings(plugin_bindings)
        .with_friendly_name(format!("component-test-{fixture_id}"));
    if let Some(server) = server {
        host_builder = host_builder.with_http_handler(server);
    }
    for plugin in plugins {
        host_builder = host_builder.with_plugin(plugin)?;
    }
    // The pinned wash-runtime Host::start future owns a transactional rollback
    // guard, so cancellation by this timeout stops partially started services.
    let host = tokio::time::timeout(
        builder.start_timeout,
        host_builder.build().context("building host")?.start(),
    )
    .await
    .map_err(|_| anyhow::anyhow!("starting host timed out after {:?}", builder.start_timeout))?
    .context("starting host")?;
    let mut workload_ids = Vec::new();
    for descriptor in F::DESCRIPTOR.components() {
        let id = workload_id(descriptor.target);
        workload_ids.push(id.clone());
        let started = match workload(builder, artifacts, descriptor) {
            Ok(workload) => start_workload(&host, id, workload, builder.start_timeout).await,
            Err(error) => Err(error),
        };
        if let Err(error) = started {
            cleanup_failed_start(&host, &workload_ids, builder.stop_timeout).await;
            return Err(error).with_context(|| format!("starting `{}`", descriptor.package));
        }
    }
    let messaging_mock = messaging.as_ref().map(|_| builder.messaging_mock.clone());
    if let (Some(driver), Some(mock)) = (&messaging, &messaging_mock)
        && let Err(error) = driver.observe(mock.clone()).await
    {
        cleanup_failed_start(&host, &workload_ids, builder.stop_timeout).await;
        return Err(error);
    }
    Ok(RunningFixture {
        host,
        workload_ids,
        http,
        messaging,
        messaging_mock,
        marker: PhantomData,
    })
}

/// The workload the cluster would deploy for one component of the fixture.
fn workload<F: FixtureDeclaration>(
    builder: &FixtureBuilder<F>,
    artifacts: &HashMap<String, Artifact>,
    descriptor: ComponentBuild,
) -> Result<Workload> {
    let artifact = artifacts
        .get(descriptor.package)
        .with_context(|| format!("missing verified artifact `{}`", descriptor.package))?;
    let config = builder
        .components
        .get(descriptor.package)
        .with_context(|| format!("missing component configuration `{}`", descriptor.package))?;
    let mut interfaces = builder.interfaces.clone();
    if let Some(host) = &builder.http_host
        && descriptor.role == ComponentRole::Primary
    {
        let mut interface = WitInterface::from("wasi:http/incoming-handler@0.3.0");
        interface.config.insert("host", host.clone());
        merge_interface(&mut interfaces, interface)?;
    }
    if !config.subscriptions.is_empty() {
        let mut interface = WitInterface::from("wasmcloud:nats/core-handler,core,jetstream@0.1.0");
        interface
            .config
            .insert("core-subscriptions", config.subscriptions.join(","));
        interfaces.push(interface);
    }
    Ok(Workload {
        namespace: "component-test".into(),
        name: descriptor.package.into(),
        annotations: HashMap::new(),
        service: None,
        components: vec![Component {
            name: descriptor.target.to_string(),
            bytes: Bytes::copy_from_slice(&artifact.bytes),
            digest: Some(artifact.digest.clone()),
            local_resources: LocalResources {
                config: config.config.clone(),
                environment: config.environment.clone(),
                volume_mounts: config.volume_mounts.clone(),
                allowed_hosts: config.allowed_hosts.clone().into(),
                ..Default::default()
            },
            pool_size: 1,
            max_invocations: -1,
            max_concurrency: 1,
            ..Default::default()
        }],
        host_interfaces: interfaces,
        volumes: builder.volumes.clone(),
        owner: None,
        plugin_secrets: Vec::new(),
    })
}

async fn start_workload(
    host: &Arc<Host>,
    workload_id: String,
    workload: Workload,
    timeout: Duration,
) -> Result<()> {
    let request = WorkloadStartRequest {
        workload_id,
        workload,
    };
    let status = tokio::time::timeout(timeout, host.workload_start(request))
        .await
        .map_err(|_| anyhow::anyhow!("timed out after {timeout:?}"))??
        .workload_status;
    if status.workload_state != WorkloadState::Running {
        bail!(
            "workload did not reach Running: {:?}: {}",
            status.workload_state,
            status.message
        );
    }
    Ok(())
}

async fn cleanup_failed_start(host: &Arc<Host>, workload_ids: &[String], timeout: Duration) {
    for workload_id in workload_ids {
        let _ = stop_workload(host, workload_id, timeout).await;
    }
    let _ = tokio::time::timeout(timeout, Arc::clone(host).stop()).await;
}

pub(crate) async fn stop_workload(
    host: &Arc<Host>,
    workload_id: &str,
    timeout: Duration,
) -> Result<()> {
    let request = WorkloadStopRequest {
        workload_id: workload_id.to_owned(),
    };
    let status = tokio::time::timeout(timeout, host.workload_stop(request))
        .await
        .map_err(|_| anyhow::anyhow!("timed out after {timeout:?}"))??
        .workload_status;
    match status.workload_state {
        WorkloadState::Stopping | WorkloadState::Completed | WorkloadState::NotFound => Ok(()),
        state => bail!("{state:?}: {}", status.message),
    }
}

impl<F> RunningFixture<F> {
    pub(crate) async fn stop_messaging_monitors(&mut self, timeout: Duration) -> Result<()> {
        if let Some(driver) = &self.messaging {
            tokio::time::timeout(timeout, driver.stop_observer()).await??;
        }
        Ok(())
    }

    pub(crate) fn context(
        &self,
        descriptor: &'static component_test_model::TestDescriptor,
        handles: HashMap<std::any::TypeId, Arc<dyn std::any::Any + Send + Sync>>,
        transcript: VecDeque<String>,
        telemetry: TelemetryCapture,
    ) -> TestContext<F> {
        TestContext {
            descriptor,
            http: self.http.clone(),
            messaging: self.messaging.clone(),
            messaging_mock: self.messaging_mock.clone(),
            telemetry,
            handles,
            transcript,
            marker: PhantomData,
        }
    }
}
