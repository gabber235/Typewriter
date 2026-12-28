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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: PageHeading(
                    title: "Services",
                    subtext: "Your servers, and what runs on them.",
                  ),
                ),
                if (!guiding)
                  Padding(
                    padding: EdgeInsets.all(context.spacing.space4),
                    child: Rises(
                      child: Builder(
                        builder: (context) => Button(
                          label: "Connect a server",
                          icon: const Icon(Icons.add),
                          strength: ButtonStrength.solid,
                          command: ItemCommands.create,
                          onPressed: () => showConnectServerGuide(context),
                        ),
                      ),
                    ),
                  ),
              ],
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
    );
  }
}
