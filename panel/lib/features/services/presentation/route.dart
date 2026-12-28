import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The servers of an organization and what runs on them.
///
/// The page watches the projected service list for names that include unsaved
/// identity edits, while topology remains an independent live projection. As
/// long as there is nothing to show, the page is the guide that connects the
/// first server.
@RoutePage()
class ServicesPage extends HookConsumerWidget {
  const ServicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(projectedServicesProvider);
    final topologyAsync = ref.watch(organizationTopologyProvider);
    // The guide of the first server stays until a person has read its end.
    final finishing = useState(false);
    final services = servicesAsync.value;
    final topology = topologyAsync.value;
    final guiding =
        finishing.value ||
        (services != null &&
            topology != null &&
            ServicesGraph.isEmpty(services, topology));

    return Pane(
      id: "services",
      primary: true,
      borderRadius: context.shapes.largeBorderRadius,
      margin: EdgeInsets.only(
        top: context.spacing.space2,
        left: context.spacing.space2,
        right: context.isMobile ? context.spacing.space2 : 0,
      ),
      child: Section(
        margin: EdgeInsets.zero,
        child: Stack(
          children: [
            Positioned.fill(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PageHeading(
                    title: "Services",
                    subtext: guiding
                        ? null
                        : _status(
                            services == null ? null : topology,
                            ref.watch(serviceConnectionsProvider),
                          ),
                  ),
                  Expanded(
                    child: servicesAsync(
                      name: "Services",
                      loading: const Shimmer(
                        label: "services",
                        child: ServicesSample(),
                      ),
                      builder: (services) => topologyAsync(
                        name: "Runtime topology",
                        loading: const Shimmer(
                          label: "services",
                          child: ServicesSample(),
                        ),
                        builder: (topology) => ServicesGraph(
                          services: services,
                          topology: topology,
                          guide: guiding
                              ? ConnectServerGuide(
                                  onConnected: () => finishing.value = true,
                                  onDone: () => finishing.value = false,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!guiding)
              Positioned(
                right: context.spacing.space4,
                bottom: context.spacing.space4,
                child: Rises(
                  child: Builder(
                    builder: (context) => Button(
                      label: "Connect a server",
                      icon: const Icon(Icons.add_rounded),
                      strength: ButtonStrength.solid,
                      size: ButtonSize.large,
                      command: ItemCommands.create,
                      onPressed: () => showConnectServerGuide(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// How the servers are doing, or nothing yet while that is unknown.
  String _status(
    skir.OrganizationTopologySnapshot? topology,
    Map<skir.RecordId, bool> connections,
  ) {
    if (topology == null) return "";
    final total = topology.hosts.length;
    final online = topology.hosts
        .where((host) => connections[host.serviceId] ?? false)
        .length;
    return switch ((online, total)) {
      (_, 0) => "Select a service to see its details.",
      (1, 1) => "Your server is online.",
      (0, 1) => "Your server is offline.",
      (0, _) => "All $total servers are offline.",
      (1, _) => "1 of $total servers is online.",
      _ when online == total => "All $total servers are online.",
      _ => "$online of $total servers are online.",
    };
  }
}
