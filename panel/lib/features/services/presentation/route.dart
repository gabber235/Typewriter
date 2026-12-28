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
    final finder = useMemoized(GraphGuide.new);
    useEffect(() => finder.dispose, [finder]);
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
                  _Heading(
                    finder: finder,
                    services: services,
                    topology: topology,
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
                          finder: finder,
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
}

/// Teaches the words of the page, and leads to what needs a person.
class _Heading extends StatelessWidget {
  const _Heading({
    required this.finder,
    required this.services,
    required this.topology,
  });

  final GraphGuide finder;

  /// Null while they load.
  final List<skir.Service>? services;
  final skir.OrganizationTopologySnapshot? topology;

  @override
  Widget build(BuildContext context) {
    final side = context.responsive(mobile: 16.0, tablet: 24.0, desktop: 32.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeading(
          title: "Services",
          subtext: servicesSummary,
          padding: EdgeInsets.fromLTRB(side, side, side, 0),
        ),
        Padding(
          // The marks begin where the text above them does.
          padding: EdgeInsets.fromLTRB(
            side - context.spacing.space1,
            context.spacing.space2,
            side,
            context.spacing.space2,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: context.spacing.space1,
              children: [
                const ServicesLegend(),
                // Its place stays, so the page does not move when it comes.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 28),
                  child: switch ((services, topology)) {
                    (final services?, final topology?) => _Troubled(
                      finder: finder,
                      services: services,
                      topology: topology,
                    ),
                    _ => const SizedBox.shrink(),
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Counts what needs attention and goes to the next of it with every press.
class _Troubled extends HookConsumerWidget {
  const _Troubled({
    required this.finder,
    required this.services,
    required this.topology,
  });

  final GraphGuide finder;
  final List<skir.Service> services;
  final skir.OrganizationTopologySnapshot topology;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = useRef<SelectableIdentifier?>(null);
    final troubled = ServiceFaces(
      services,
      topology,
      ref.watch(serviceConnectionsProvider),
    ).troubled(ServicesOverview.of(services, topology));
    if (troubled.isEmpty) return const SizedBox.shrink();
    return Button(
      label: troubled.length == 1
          ? "1 needs attention"
          : "${troubled.length} need attention",
      icon: const Icon(Icons.warning_amber_rounded),
      size: ButtonSize.small,
      color: context.colors.warning,
      tooltip: "Go to the next one",
      onPressed: () {
        final before = last.value;
        final at = before == null ? -1 : troubled.indexOf(before);
        final next = troubled[(at + 1) % troubled.length];
        last.value = next;
        ref.read(selectionProvider.notifier).selectAll([next]);
        finder.goTo(GraphIdentifier(next.id));
      },
    );
  }
}
