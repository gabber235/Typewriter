import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/network.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The services page of Acme: the graph of its services, hosts, Realms and
/// engines, the guide that connects a server and the inspector of what is
/// selected.
///
/// Without services the page is the guide, and otherwise "Connect a server"
/// opens it. Its last step takes any ten letters and numbers, such as
/// `ABCDE12345`, and adds a service, slowly or with a failure. Every service,
/// host, Realm and engine to select is listed by what it is and the state it is
/// in. What happens to a server while a person watches is in the story
/// "Services while they change".
@widgetbook.UseCase(
  name: "Services page",
  type: ServicesPage,
  path: "Organization/Services",
)
Widget servicesPageUseCase(BuildContext context) {
  final scenario = completeTopologyScenario();
  final topology = scenario.topology;
  final singleHost = _singleHost(scenario);
  final answers = context.knobs.object.dropdown(
    label: "New service",
    options: const ["Added at once", "Added slowly", "Refused"],
    initialOption: "Added at once",
  );
  final refusal = answers == "Refused"
      ? StateError("The registration token is unknown")
      : null;
  final unreachable = StateError("The services backend is unreachable");
  return Story([
    signedIn(ada, organization: acme),
    if (answers == "Added slowly") latency(const Duration(seconds: 3)),
    ...context.knobs.traits("Services", {
      "Complete": [
        servicesService(
          services: scenario.services,
          topology: topology,
          commandFailure: refusal,
        ),
      ],
      "Small network": [
        servicesService(
          services: smallNetwork().services,
          topology: smallNetwork().topology,
          commandFailure: refusal,
        ),
      ],
      "Large network": [
        servicesService(
          services: largeNetwork().services,
          topology: largeNetwork().topology,
          commandFailure: refusal,
        ),
      ],
      "Single host": [
        servicesService(
          services: singleHost.services,
          topology: singleHost.topology,
          commandFailure: refusal,
        ),
      ],
      "No services": [servicesService(commandFailure: refusal)],
      "Services loading": [servicesService(services: null, topology: topology)],
      "Services failing": [
        servicesService(
          services: null,
          topology: topology,
          failure: unreachable,
        ),
      ],
      "Topology loading": [
        servicesService(services: scenario.services, topologyArrives: false),
      ],
      "Topology failing": [
        servicesService(
          services: scenario.services,
          topologyArrives: false,
          failure: unreachable,
        ),
      ],
    }),
    ...context.knobs.traits("Selected", {
      "Nothing": const [],
      for (final service in scenario.services)
        "Service ${service.name}, ${service.state?.status == skir.ServiceStatus.online ? "online" : "offline"}":
            [
              selected([ServiceIdentifier(service.serviceId)]),
            ],
      for (final host in topology.hosts)
        hostOption(host): [
          selected([ServiceHostIdentifier(host.hostId)]),
        ],
      for (final realm in topology.realms)
        "Realm ${realm.realmId.id}, ${childRuntimeStatusLabel(realm.state.status)}":
            [
              selected([RealmInstanceIdentifier(realm.realmId)]),
            ],
      for (final engine in topology.engines)
        "Engine ${engine.engineId.id}, ${childRuntimeStatusLabel(engine.state.status)}":
            [
              selected([EngineInstanceIdentifier(engine.engineId)]),
            ],
    }),
  ], at: PanelLocation.route(organizationPage(const ServicesRoute())));
}

/// The page while something happens to the servers of a small or a large
/// network. The buttons above it do what a server would do by itself.
@widgetbook.UseCase(
  name: "Services while they change",
  type: ServicesGraph,
  path: "Organization/Services",
)
Widget changingServicesUseCase(BuildContext context) => _ChangingServices(
  key: ValueKey(
    context.knobs.object.dropdown(
      label: "Network",
      options: const ["Small", "Large"],
      initialOption: "Small",
    ),
  ),
);

class _ChangingServices extends HookWidget {
  const _ChangingServices({required ValueKey<String> super.key});

  /// An engine stops and starts about this fast.
  static const _stops = Duration(milliseconds: 1500);
  static const _starts = Duration(milliseconds: 2500);

  @override
  Widget build(BuildContext context) {
    final scenario = useRef(
      key == const ValueKey("Large") ? largeNetwork() : smallNetwork(),
    );
    final joined = useRef(0);
    final backend = useMemoized(
      () => FakeServicesService(
        services: scenario.value.services,
        topology: scenario.value.topology,
      ),
    );
    void become(TopologyScenario next) {
      if (!context.mounted) return;
      scenario.value = next;
      backend.become(services: next.services, topology: next.topology);
    }

    void engine(skir.ChildRuntimeStatus status) =>
        become(withEngine(scenario.value, status));
    Future<void> restart() async {
      engine(skir.ChildRuntimeStatus.quiescing);
      await Future<void>.delayed(_stops);
      engine(skir.ChildRuntimeStatus.staging);
      await Future<void>.delayed(_starts);
      engine(skir.ChildRuntimeStatus.active);
    }

    Future<void> join() async {
      become(withNewServer(scenario.value, ++joined.value));
      await Future<void>.delayed(_starts);
      engine(skir.ChildRuntimeStatus.active);
    }

    Widget happens(String label, VoidCallback onPressed) =>
        Button(label: label, size: ButtonSize.small, onPressed: onPressed);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProviderScope(
            child: Container(
              color: context.colors.canvas,
              padding: EdgeInsets.all(context.spacing.space3),
              child: Wrap(
                spacing: context.spacing.space3,
                runSpacing: context.spacing.space3,
                children: [
                  happens("A server joins", join),
                  happens("An engine restarts", restart),
                  happens(
                    "An engine fails",
                    () => engine(skir.ChildRuntimeStatus.failed),
                  ),
                  happens(
                    "A server leaves or returns",
                    () => become(withServerToggled(scenario.value)),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, place) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: place.biggest),
                child: Story(
                  [signedIn(ada, organization: acme), servicesOf(backend)],
                  at: PanelLocation.route(
                    organizationPage(const ServicesRoute()),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The guide on the page of an organization without servers. Any ten letters
/// and numbers, such as `ABCDE12345`, are a token here, unless it is refused.
@widgetbook.UseCase(
  name: "Connect a server",
  type: ConnectServerGuide,
  path: "Organization/Services",
)
Widget connectServerUseCase(BuildContext context) {
  final step = context.knobs.object.dropdown(
    label: "Starts at",
    options: const ["The first step", "The token", "Connected"],
    initialOption: "The first step",
  );
  final fails = context.knobs.boolean(label: "Fails", initialValue: false);
  return Story(
    [
      signedIn(ada, organization: acme),
      latency(const Duration(milliseconds: 1500)),
      servicesService(
        commandFailure: fails ? StateError("The service is away") : null,
      ),
    ],
    at: PanelLocation.route(organizationPage(const ServicesRoute())),
    presses: [
      if (step != "The first step") Press.on("Enter the token"),
      if (step == "Connected") Press.typing("ABCDE12345"),
    ],
  );
}

/// How the story names [host] among the resources it can select.
String hostOption(skir.ServiceHost host) =>
    "Host ${host.hostId.id}, ${hostRuntimeStatusLabel(host.state.status)}";

/// The first host of [scenario] with what runs on it.
TopologyScenario _singleHost(TopologyScenario scenario) {
  final host = scenario.topology.hosts.first;
  return TopologyScenario(
    topology: skir.OrganizationTopologySnapshot(
      hosts: [host],
      realms: [
        for (final realm in scenario.topology.realms)
          if (realm.ownerHost.id == host.hostId) realm,
      ],
      engines: [
        for (final engine in scenario.topology.engines)
          if (engine.ownerHost.id == host.hostId) engine,
      ],
    ),
    services: [
      for (final service in scenario.services)
        if (service.serviceId == host.serviceId) service,
    ],
  );
}
