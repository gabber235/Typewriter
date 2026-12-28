import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Logical pixel size of one cell in the services topology graph.
const double servicesGraphCellSize = 44;
const int _nodeWidth = 4;
const int _nodeHeight = 4;

/// Projects organization services and runtime topology into the shared graph UI.
///
/// Service identities are the source for custom service nodes and host labels.
/// Topology supplies hosts and child runtime observations. A host is linked to
/// its Realm and engine children only when both endpoints are present, so stale
/// or partial observations remain visible without drawing false relationships.
/// Connectivity comes from service heartbeats, not runtime lifecycle status.
class ServicesGraph extends ConsumerWidget {
  const ServicesGraph({
    required this.services,
    required this.topology,
    this.guide,
    super.key,
  });

  final List<skir.Service> services;
  final skir.OrganizationTopologySnapshot topology;

  /// Stands in the place of the graph.
  final Widget? guide;

  /// Whether there is nothing to draw: a host shows only once its topology is
  /// known.
  static bool isEmpty(
    List<skir.Service> services,
    skir.OrganizationTopologySnapshot topology,
  ) =>
      topology.hosts.isEmpty &&
      topology.realms.isEmpty &&
      topology.engines.isEmpty &&
      !services.any((service) => service.isCustom);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (guide case final guide?) {
      return StateSwitch(
        content: null,
        // From the top, so nothing moves when a step opens.
        cover: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(
              context.isMobile
                  ? context.spacing.space4
                  : context.spacing.space8,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: guide,
            ),
          ),
        ),
      );
    }
    final projection = _project(context, ref);
    final data = const ServicesPackedLayout().layout(
      cellSize: servicesGraphCellSize,
      nodes: projection.nodes,
      connections: projection.connections,
    );
    return StateSwitch(
      content: Rises(child: Graph(data: data)),
      cover: null,
    );
  }

  /// Builds a render projection without mutating either provider owned model.
  ///
  /// Custom services without a host are included directly. Host nodes join by
  /// service identity, and child runtime nodes join by owner host identity. The
  /// resulting edge list is filtered again before layout as a defensive boundary
  /// against partial topology snapshots.
  _ServicesGraphProjection _project(BuildContext context, WidgetRef ref) {
    final availability = ref.watch(serviceConnectionsProvider);
    final servicesById = {
      for (final service in services) service.serviceId: service,
    };
    final hostsById = {for (final host in topology.hosts) host.hostId: host};
    final hostServiceIds = topology.hosts.map((host) => host.serviceId).toSet();
    final items = <_ServiceGraphItem>[
      for (final service in services)
        if (service.isCustom && !hostServiceIds.contains(service.serviceId))
          _customServiceItem(
            context,
            service,
            availability[service.serviceId] ?? false,
          ),
      for (final host in topology.hosts)
        _hostItem(
          context,
          host,
          servicesById[host.serviceId],
          availability[host.serviceId] ?? false,
        ),
      for (final realm in topology.realms)
        _realmItem(
          context,
          ref,
          realm,
          hostsById[realm.ownerHost.id],
          servicesById,
          availability,
        ),
      for (final engine in topology.engines)
        _engineItem(
          context,
          engine,
          hostsById[engine.ownerHost.id],
          servicesById,
          availability,
        ),
    ];
    final nodes = [
      for (final item in items)
        ServicesPackedNode(
          id: item.graphId,
          width: _nodeWidth,
          height: _nodeHeight,
          builder: (_) => _ServiceGraphNode(item: item),
        ),
    ];

    final nodeIds = nodes.map((node) => node.id).toSet();
    final connections = <ServicesPackedConnection?>[
      for (final realm in topology.realms)
        if (hostsById.containsKey(realm.ownerHost.id))
          _connection(
            id: "${realm.ownerHost.id.id}:realm:${realm.realmId.id}",
            source: ServiceHostIdentifier(realm.ownerHost.id),
            target: RealmInstanceIdentifier(realm.realmId),
            color: realmServiceRoleColor,
            nodeIds: nodeIds,
          ),
      for (final engine in topology.engines)
        if (hostsById.containsKey(engine.ownerHost.id))
          _connection(
            id: "${engine.ownerHost.id.id}:engine:${engine.engineId.id}",
            source: ServiceHostIdentifier(engine.ownerHost.id),
            target: EngineInstanceIdentifier(engine.engineId),
            color: engineServiceRoleColor,
            nodeIds: nodeIds,
          ),
    ];
    return _ServicesGraphProjection(
      nodes: nodes,
      connections: connections.whereType<ServicesPackedConnection>().toList(),
    );
  }

  /// Creates an edge only when both projected endpoint nodes exist.
  ServicesPackedConnection? _connection({
    required String id,
    required SelectableIdentifier source,
    required SelectableIdentifier target,
    required Color color,
    required Set<GraphIdentifier> nodeIds,
  }) {
    final sourceId = GraphIdentifier(source.id);
    final targetId = GraphIdentifier(target.id);
    if (!nodeIds.contains(sourceId) || !nodeIds.contains(targetId)) return null;
    return ServicesPackedConnection(
      id: id,
      source: sourceId,
      target: targetId,
      color: color,
    );
  }

  _ServiceGraphItem _customServiceItem(
    BuildContext context,
    skir.Service service,
    bool connected,
  ) => _ServiceGraphItem(
    selectableId: ServiceIdentifier(service.serviceId),
    title: service.displayName,
    badge: "${service.role.label.formatted} service",
    status: connected ? "Connected" : "Offline",
    tone: connected ? StatusTone.active : StatusTone.offline,
    color: service.color,
    icon: service.icon,
    available: connected,
  );

  _ServiceGraphItem _hostItem(
    BuildContext context,
    skir.ServiceHost host,
    skir.Service? service,
    bool connected,
  ) {
    final status = connected
        ? hostRuntimeStatusLabel(host.state.status)
        : "Offline";
    return _ServiceGraphItem(
      selectableId: ServiceHostIdentifier(host.hostId),
      title: service?.displayName ?? _recordLabel(host.hostId),
      badge: host.entrypoint == "PAPER" ? "Paper host" : "Standalone host",
      status: status,
      tone: connected
          ? topologyHostStatusTone(host.state.status)
          : StatusTone.offline,
      color: service?.color ?? standaloneServiceColor,
      icon: host.entrypoint == "PAPER"
          ? Icons.sports_esports_outlined
          : Icons.cloud_outlined,
      available: connected,
    );
  }

  _ServiceGraphItem _realmItem(
    BuildContext context,
    WidgetRef ref,
    skir.RealmInstance realm,
    skir.ServiceHost? host,
    Map<skir.RecordId, skir.Service> services,
    Map<skir.RecordId, bool> connections,
  ) {
    final service = host == null ? null : services[host.serviceId];
    final connected = connections[service?.serviceId] ?? false;
    return _ServiceGraphItem(
      selectableId: RealmInstanceIdentifier(realm.realmId),
      title: realm.ownerHost.name.formatted,
      badge: "Realm",
      status: connected
          ? childRuntimeStatusLabel(realm.state.status)
          : "Host offline",
      tone: connected
          ? topologyChildRuntimeStatusTone(realm.state.status)
          : StatusTone.offline,
      color: realmServiceRoleColor,
      icon: Icons.cloud_outlined,
      available: connected,

      onDoubleTap: connected && host != null
          ? () => _openRealm(context, ref, realm.realmId)
          : null,
    );
  }

  _ServiceGraphItem _engineItem(
    BuildContext context,
    skir.EngineInstance engine,
    skir.ServiceHost? host,
    Map<skir.RecordId, skir.Service> services,
    Map<skir.RecordId, bool> connections,
  ) {
    final service = host == null ? null : services[host.serviceId];
    final connected = connections[service?.serviceId] ?? false;
    return _ServiceGraphItem(
      selectableId: EngineInstanceIdentifier(engine.engineId),
      title: "${engine.target.engineId} ${engine.target.versionConstraint}",
      badge: "Engine",
      status: connected
          ? childRuntimeStatusLabel(engine.state.status)
          : "Host offline",
      tone: connected
          ? topologyChildRuntimeStatusTone(engine.state.status)
          : StatusTone.offline,
      color: engineServiceRoleColor,
      icon: Icons.memory_outlined,
      available: connected,
    );
  }

  void _openRealm(BuildContext context, WidgetRef ref, skir.RecordId realmId) {
    final organizationId = ref.read(organizationIdProvider);
    if (organizationId == null) return;
    context.router.navigate(realmNavigationRoute(organizationId, realmId));
  }
}

/// Renders one projected service or runtime item inside the shared selector.
///
/// Selection is handled by the shared graph interaction model. The node only
/// supplies labels, status emphasis, and the optional navigation callback.
class _ServiceGraphNode extends HookWidget {
  const _ServiceGraphNode({required this.item});

  final _ServiceGraphItem item;

  @override
  Widget build(BuildContext context) {
    final focusNode = useFocusNode();
    return Selector(
      selectableId: item.selectableId,
      focusNode: focusNode,
      onDoubleTap: item.onDoubleTap,
      // The selector makes the card a selectable button; the label reads
      // it as kind, name and status instead of every text it shows.
      builder: (isSelected, isFocused, isHovered) => Semantics(
        label: "${item.badge}, ${item.title}, ${item.status}",
        excludeSemantics: true,
        child: ColoredBox(
          color: Surface.colorOf(context),
          child: Opacity(
            opacity: item.available || isSelected ? 1 : 0.58,
            child: _ServiceCard(
              item: item,
              isSelected: isSelected,
              isFocused: isFocused,
              isHovered: isHovered,
            ),
          ),
        ),
      ),
    );
  }
}

/// Made up services, for the shapes of [Shimmer] and [Ghost].
class ServicesSample extends StatelessWidget {
  const ServicesSample({super.key});

  static const _services = [
    ("Paper host", "Survival", "Online"),
    ("Realm", "Main realm", "Active"),
    ("Engine", "Paper 26.1", "Active"),
    ("Standalone host", "Backup machine", "Offline"),
    ("Paper host", "Creative", "Online"),
    ("Engine", "Paper 26.1", "Starting"),
    ("Paper host", "Lobby", "Online"),
    ("Realm", "Test realm", "Active"),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) {
      const cell = (_nodeWidth + 1) * servicesGraphCellSize;
      final cards =
          (place.maxWidth / cell).ceil() * (place.maxHeight / cell).ceil();
      return SingleChildScrollView(
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.all(context.spacing.space6),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: servicesGraphCellSize,
          runSpacing: servicesGraphCellSize,
          children: [
            for (var i = 0; i < cards; i++)
              if (_services[i % _services.length] case (
                final badge,
                final title,
                final status,
              ))
                _ServiceCard(
                  item: _ServiceGraphItem(
                    selectableId: ServiceIdentifier(
                      skir.recordId("service:sample"),
                    ),
                    title: title,
                    badge: badge,
                    status: status,
                    tone: StatusTone.active,
                    color: standaloneServiceColor,
                    icon: Icons.cloud_outlined,
                    available: true,
                  ),
                ),
          ],
        ),
      );
    },
  );
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.item,
    this.isSelected = false,
    this.isFocused = false,
    this.isHovered = false,
  });

  final _ServiceGraphItem item;
  final bool isSelected;
  final bool isFocused;
  final bool isHovered;

  @override
  Widget build(BuildContext context) => GridSelectableCard(
    title: item.title,
    baseColor: item.color,
    onBaseColor: item.color.on(context),
    badgeOnColor: item.color.on(context),
    isSelected: isSelected,
    isFocused: isFocused,
    isHovered: isHovered,
    badgeLabel: item.badge,
    header: Icon(item.icon, size: 30),
    footer: StatusIndicator(
      label: item.status,
      tone: item.tone,
      ink: isSelected ? item.color.on(context) : null,
    ),
    width: _nodeWidth * servicesGraphCellSize,
    height: _nodeHeight * servicesGraphCellSize,
  );
}

class _ServicesGraphProjection {
  const _ServicesGraphProjection({
    required this.nodes,
    required this.connections,
  });

  final List<ServicesPackedNode> nodes;
  final List<ServicesPackedConnection> connections;
}

/// Display state for one selectable graph node.
///
/// [available] controls the de emphasis applied to stale or offline records.
/// Selection and navigation remain presentation concerns and do not alter the
/// underlying service or topology projections.
class _ServiceGraphItem {
  const _ServiceGraphItem({
    required this.selectableId,
    required this.title,
    required this.badge,
    required this.status,
    required this.tone,
    required this.color,
    required this.icon,
    required this.available,
    this.onDoubleTap,
  });

  final SelectableIdentifier selectableId;
  final String title;
  final String badge;
  final String status;
  final StatusTone tone;
  final Color color;
  final IconData icon;
  final bool available;
  final VoidCallback? onDoubleTap;

  GraphIdentifier get graphId => GraphIdentifier(selectableId.id);
}

/// Maps operational host states to the few tones a person has to know.
StatusTone topologyHostStatusTone(skir.HostRuntimeStatus status) =>
    switch (status) {
      skir.HostRuntimeStatus.active => StatusTone.active,
      skir.HostRuntimeStatus.reconciling => StatusTone.working,
      skir.HostRuntimeStatus.drifted => StatusTone.warning,
      skir.HostRuntimeStatus.failed => StatusTone.error,
      skir.HostRuntimeStatus.offline ||
      skir.HostRuntimeStatus_unknown() => StatusTone.offline,
    };

StatusTone topologyChildRuntimeStatusTone(skir.ChildRuntimeStatus status) =>
    switch (status) {
      skir.ChildRuntimeStatus.active => StatusTone.active,
      skir.ChildRuntimeStatus.staging ||
      skir.ChildRuntimeStatus.quiescing => StatusTone.working,
      skir.ChildRuntimeStatus.drifted => StatusTone.warning,
      skir.ChildRuntimeStatus.failed => StatusTone.error,
      skir.ChildRuntimeStatus.absent ||
      skir.ChildRuntimeStatus.rolledBack ||
      skir.ChildRuntimeStatus_unknown() => StatusTone.offline,
    };

String _recordLabel(skir.RecordId id) {
  final value = id.id.split(":").last.replaceAll("`", "");
  return value.formatted;
}
