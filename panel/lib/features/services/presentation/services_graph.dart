import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Logical pixel size of one cell in the services graph.
const double servicesGraphCellSize =
    ServiceCard.headHeight / ServicesLayout.headHeight;

/// The hosts of an organization with what runs on them, the realms their
/// engines play, and the services that only connect.
///
/// Whether something is there comes from the heartbeats of its service, not
/// from the last thing its runtime told.
class ServicesGraph extends HookConsumerWidget {
  const ServicesGraph({
    required this.services,
    required this.topology,
    this.guide,
    this.finder,
    super.key,
  });

  final List<skir.Service> services;
  final skir.OrganizationTopologySnapshot topology;

  /// Stands in the place of the graph.
  final Widget? guide;

  /// Brings the graph to one service.
  final GraphGuide? finder;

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
    final faces = ServiceFaces(
      services,
      topology,
      ref.watch(serviceConnectionsProvider),
    );
    final overview = useMemoized(
      () => ServicesOverview.of(services, topology),
      [services, topology],
    );
    final narrow = context.isMobile;
    final before = useRef<(bool, Map<String, ServicesPlace>)?>(null);
    final layout = useMemoized(
      () => ServicesLayout.place(
        overview,
        narrow: narrow,
        // A column as wide as a phone has no places a wide page can keep.
        previous: switch (before.value) {
          (final wasNarrow, final places) when wasNarrow == narrow => places,
          _ => const {},
        },
      ),
      [overview, narrow],
    );
    before.value = (narrow, layout.places);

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

    final selected = {for (final id in ref.watch(selectionProvider)) id.id};
    final quiet = context.colors.borderSubtle;
    final lit = context.colors.selection;
    bool follows(ServicesLink link) => [
      link.engine,
      link.host,
      link.realm,
      link.source,
    ].any((end) => selected.contains(end.id));
    GraphElement element(
      String id,
      GraphGridRect rect,
      WidgetBuilder builder, {
      int priority = 0,
      bool takesFocus = true,
      Color? color,
    }) => GraphElement(
      color: color,
      id: GraphIdentifier(id),
      x: rect.x,
      y: rect.y,
      width: rect.width,
      height: rect.height,
      priority: priority,
      takesFocus: takesFocus,
      builder: builder,
    );

    final cards = [for (final group in overview.groups) ...group.cards];
    return StateSwitch(
      content: Rises(
        child: Graph(
          framing: GraphFraming.overview,
          guide: finder,
          data: GraphData(
            cellSize: servicesGraphCellSize,
            elements: [
              for (final MapEntry(key: kind, value: rect)
                  in layout.captions.entries)
                element(
                  "caption:${kind.name}",
                  rect,
                  (_) => ServicesCaption(kind),
                  takesFocus: false,
                ),
              for (final card in cards) ...[
                element(
                  card.id.id,
                  layout.rects[card.id.id]!,
                  (_) => _ServiceNode(
                    id: card.id,
                    face: faces.of(card.id),
                    onOpen: _opens(context, ref, card.id, faces),
                  ),
                  color: _onMap(context, faces.of(card.id)),
                ),
                for (final part in card.parts)
                  element(
                    part.id,
                    layout.rects[part.id]!,
                    (_) => _PartNode(
                      id: part,
                      face: faces.of(part),
                      onOpen: _opens(context, ref, part, faces),
                    ),
                    priority: 1,
                    color: _onMap(context, faces.of(part)),
                  ),
              ],
            ],
            edges: [
              // What is selected lies on top.
              for (final link in overview.links.sortedBy<num>(
                (link) => follows(link) ? 1 : 0,
              ))
                GraphEdge(
                  id: link.engine.id,
                  source: GraphIdentifier(link.source.id),
                  target: GraphIdentifier(link.host.id),
                  color: follows(link) ? lit : quiet,
                  path: layout.paths[link.engine.id],
                ),
            ],
          ),
        ),
      ),
      cover: null,
    );
  }

  /// Its own color, unless somebody should look at it.
  Color _onMap(BuildContext context, ServiceFace face) =>
      switch (face.health.tone) {
        StatusTone.warning => context.colors.warning,
        StatusTone.error => context.colors.danger,
        final tone => switch (face.kind) {
          ServiceKind.host => context.colors.contentSecondary.withValues(
            alpha: 0.35,
          ),
          _ when tone.quiet => context.colors.offline,
          final kind => kind.color,
        },
      };

  /// A realm that is there opens with a double tap.
  VoidCallback? _opens(
    BuildContext context,
    WidgetRef ref,
    SelectableIdentifier id,
    ServiceFaces faces,
  ) {
    if (id is! RealmInstanceIdentifier || !faces.connected(id)) return null;
    return () {
      final organizationId = ref.read(organizationIdProvider);
      if (organizationId == null) return;
      context.router.navigate(realmNavigationRoute(organizationId, id.realmId));
    };
  }
}

/// What a card or a part of one says.
@immutable
final class ServiceFace {
  const ServiceFace({
    required this.kind,
    required this.name,
    required this.description,
    required this.health,
  });

  final ServiceKind kind;
  final String name;
  final String description;
  final ServiceHealth health;

  /// Its kind, name and status, for somebody who cannot see it.
  String get spoken => "$description, $name, ${health.label}";
}

/// Tells what everything on the page is called and how it is doing.
final class ServiceFaces {
  ServiceFaces(this.services, this.topology, this.connections);

  final List<skir.Service> services;
  final skir.OrganizationTopologySnapshot topology;
  final Map<skir.RecordId, bool> connections;

  late final _services = {
    for (final service in services) service.serviceId: service,
  };
  late final _hosts = {for (final host in topology.hosts) host.hostId: host};
  late final _realms = {
    for (final realm in topology.realms) realm.realmId: realm,
  };
  late final _engines = {
    for (final engine in topology.engines) engine.engineId: engine,
  };

  bool _hostConnected(skir.RecordId id) =>
      connections[_hosts[id]?.serviceId] ?? false;

  bool connected(SelectableIdentifier id) => switch (id) {
    ServiceIdentifier(:final serviceId) => connections[serviceId] ?? false,
    ServiceHostIdentifier(:final hostId) => _hostConnected(hostId),
    RealmInstanceIdentifier(:final realmId) => _hostConnected(
      _realms[realmId]!.ownerHost.id,
    ),
    EngineInstanceIdentifier(:final engineId) => _hostConnected(
      _engines[engineId]!.ownerHost.id,
    ),
    _ => false,
  };

  ServiceFace of(SelectableIdentifier id) {
    final there = connected(id);
    ServiceHealth child(skir.RecordId host, skir.ChildRuntimeStatus status) {
      final label = there ? childRuntimeStatusLabel(status) : "Host offline";
      final tone = there
          ? topologyChildRuntimeStatusTone(status)
          : StatusTone.offline;
      // A runtime whose host is gone has a card of its own.
      final above = _hosts.containsKey(host)
          ? of(ServiceHostIdentifier(host)).health
          : null;
      return ServiceHealth(
        label,
        tone,
        repeats: above != null && (!there || above.label == label),
      );
    }

    switch (id) {
      case ServiceHostIdentifier(:final hostId):
        final host = _hosts[hostId]!;
        final service = _services[host.serviceId];
        return ServiceFace(
          kind: ServiceKind.host,
          name: service?.displayName ?? _recordLabel(hostId),
          description: host.entrypoint == "PAPER"
              ? "Paper host"
              : "Standalone host",
          health: there
              ? ServiceHealth(
                  hostRuntimeStatusLabel(host.state.status),
                  topologyHostStatusTone(host.state.status),
                )
              : const ServiceHealth("Offline", StatusTone.offline),
        );
      case RealmInstanceIdentifier(:final realmId):
        final realm = _realms[realmId]!;
        return ServiceFace(
          kind: ServiceKind.realm,
          name: realm.ownerHost.name.formatted,
          description: "Realm",
          health: child(realm.ownerHost.id, realm.state.status),
        );
      case EngineInstanceIdentifier(:final engineId):
        final engine = _engines[engineId]!;
        return ServiceFace(
          kind: ServiceKind.engine,
          name: engine.target.displayName,
          description: "Engine",
          health: child(engine.ownerHost.id, engine.state.status),
        );
      case ServiceIdentifier(:final serviceId):
        final service = _services[serviceId]!;
        return ServiceFace(
          kind: ServiceKind.other,
          name: service.displayName,
          description: "${service.role.label.formatted} service",
          health: there
              ? const ServiceHealth("Connected", StatusTone.active)
              : const ServiceHealth("Offline", StatusTone.offline),
        );
      default:
        throw ArgumentError.value(id, "id", "Is not on the services page");
    }
  }

  /// What a person should look at, one for each host: the first part with a
  /// problem, or else the host itself. A host that is gone counts when
  /// something should run on it.
  List<SelectableIdentifier> troubled(ServicesOverview overview) => [
    for (final group in overview.groups)
      for (final card in group.cards)
        if (card.parts.firstWhereOrNull(
              (part) => switch (of(part).health) {
                final health => health.needsAttention && !health.repeats,
              },
            )
            case final part?)
          part
        else if (of(card.id).health.needsAttention ||
            (card.parts.isNotEmpty && !connected(card.id)))
          card.id,
  ];
}

class _ServiceNode extends HookWidget {
  const _ServiceNode({
    required this.id,
    required this.face,
    required this.onOpen,
  });

  final SelectableIdentifier id;
  final ServiceFace face;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Selector(
    selectableId: id,
    focusNode: useFocusNode(),
    onDoubleTap: onOpen,
    builder: (isSelected, isFocused, isHovered) => Semantics(
      label: face.spoken,
      excludeSemantics: true,
      child: ServiceSurface(
        color: context.colors.surfaceRaised,
        radius: 14,
        tone: face.health.tone,
        selected: isSelected,
        focused: isFocused,
        lifted: true,
        child: SizedBox.expand(child: _card(face)),
      ),
    ),
  );
}

Widget _card(ServiceFace face) => ServiceCard(
  kind: face.kind,
  name: face.name,
  description: face.description,
  health: face.health,
);

class _PartNode extends HookWidget {
  const _PartNode({required this.id, required this.face, required this.onOpen});

  final SelectableIdentifier id;
  final ServiceFace face;
  final VoidCallback? onOpen;

  /// As much room below a part as beside it.
  static EdgeInsets roomIn(BuildContext context) => EdgeInsets.fromLTRB(
    context.spacing.space2,
    0,
    context.spacing.space2,
    context.spacing.space2,
  );

  @override
  Widget build(BuildContext context) => Selector(
    selectableId: id,
    focusNode: useFocusNode(),
    onDoubleTap: onOpen,
    builder: (isSelected, isFocused, isHovered) => Semantics(
      label: face.spoken,
      excludeSemantics: true,
      child: Padding(
        padding: roomIn(context),
        child: ServiceSurface(
          color: context.colors.surfaceRaised,
          radius: 8,
          tone: face.health.repeats ? null : face.health.tone,
          selected: isSelected,
          focused: isFocused,
          child: SizedBox.expand(child: _part(face)),
        ),
      ),
    ),
  );
}

/// The realm carries the name of its host, which is right above it.
Widget _part(ServiceFace face) => ServicePart(
  kind: face.kind,
  name: face.kind == ServiceKind.realm
      ? face.description
      : "${face.name} engine",
  health: face.health,
);

/// Made up services in the places real ones take, for the shapes of [Shimmer].
class ServicesSample extends StatelessWidget {
  const ServicesSample({super.key});

  static final _overview = () {
    ServicesCard host(int number, {bool realm = false, bool engine = true}) =>
        ServicesCard(
          ServiceHostIdentifier(skir.recordId("service_host:sample_$number")),
          parts: [
            if (realm)
              RealmInstanceIdentifier(
                skir.recordId("realm_instance:sample_$number"),
              ),
            if (engine)
              EngineInstanceIdentifier(
                skir.recordId("engine_instance:sample_$number"),
              ),
          ],
        );
    return ServicesOverview([
      ServicesGroup(
        id: "first",
        kind: ServicesGroupKind.realm,
        cards: [host(1, realm: true), host(2), host(3)],
      ),
      ServicesGroup(
        id: "second",
        kind: ServicesGroupKind.realm,
        cards: [host(4, realm: true, engine: false), host(5), host(6)],
      ),
    ], const []);
  }();

  static const _health = ServiceHealth("Running", StatusTone.active);

  @override
  Widget build(BuildContext context) {
    final layout = ServicesLayout.place(_overview, narrow: context.isMobile);
    final cards = [for (final group in _overview.groups) ...group.cards];
    Rect area(GraphGridRect rect) => Rect.fromLTWH(
      rect.x * servicesGraphCellSize,
      rect.y * servicesGraphCellSize,
      rect.width * servicesGraphCellSize,
      rect.height * servicesGraphCellSize,
    );
    final all = layout.rects.values
        .map(area)
        .reduce((all, one) => all.expandToInclude(one));
    return LayoutBuilder(
      builder: (context, place) => ClipRect(
        child: Transform(
          transform: GraphViewportController.framing(
            all,
            place.biggest,
            smallest: Graph.kGraphReadableScale,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final card in cards) ...[
                Positioned.fromRect(
                  rect: area(layout.rects[card.id.id]!),
                  child: ServiceSurface(
                    color: context.colors.surfaceRaised,
                    radius: 14,
                    child: const ServiceCard(
                      kind: ServiceKind.host,
                      name: "Survival server",
                      description: "Paper host",
                      health: _health,
                    ),
                  ),
                ),
                for (final part in card.parts)
                  Positioned.fromRect(
                    rect: area(layout.rects[part.id]!),
                    child: Padding(
                      padding: _PartNode.roomIn(context),
                      child: ServiceSurface(
                        color: context.colors.surfaceRaised,
                        radius: 8,
                        child: const ServicePart(
                          kind: ServiceKind.engine,
                          name: "Paper engine",
                          health: _health,
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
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
      skir.ChildRuntimeStatus.rolledBack ||
      skir.ChildRuntimeStatus.drifted => StatusTone.warning,
      skir.ChildRuntimeStatus.failed => StatusTone.error,
      skir.ChildRuntimeStatus.absent ||
      skir.ChildRuntimeStatus_unknown() => StatusTone.offline,
    };

String _recordLabel(skir.RecordId id) {
  final value = id.id.split(":").last.replaceAll("`", "");
  return value.formatted;
}
