import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/features/topology.dart";

/// A network with one realm, four servers that play it and a Discord bot.
TopologyScenario smallNetwork() => _network(
  realms: const [
    ("main_server", ["lobby", "survival", "creative", "minigames"]),
  ],
  others: const [("discord_bridge", "discord")],
);

/// About sixty services, as a large organization has them.
TopologyScenario largeNetwork() => _network(
  realms: [
    ("eu_main", _numbered("eu_survival", 9) + _numbered("eu_lobby", 5)),
    ("us_main", _numbered("us_survival", 6) + _numbered("us_lobby", 3)),
    ("minigames", _numbered("arena", 7)),
    ("roleplay", ["castle", "harbor", "village", "forest"]),
    ("events", ["event_stage", "event_lobby"]),
    ("staging", const []),
  ],
  idle: const ["spare_eu", "spare_us", "test_server", "old_lobby"],
  others: const [
    ("discord_bridge", "discord"),
    ("quest_analytics", "analytics"),
    ("realm_backups", "backups"),
    ("webhook_gateway", "webhooks"),
    ("store_sync", "store"),
    ("map_renderer", "maps"),
    ("vote_listener", "votes"),
    ("status_page", "status"),
  ],
);

List<String> _numbered(String name, int count) => [
  for (var number = 1; number <= count; number++) "${name}_$number",
];

TopologyScenario _network({
  required List<(String, List<String>)> realms,
  List<String> idle = const [],
  List<(String, String)> others = const [],
}) {
  var age = 0;
  skir.Service add(String name, {skir.ServiceRole? role}) => service(
    name,
    role: role,
    organization: acme.organizationId,
    createdAt: DateTime.utc(2026, 3).add(Duration(days: age++)),
  );
  final running = childRuntimeState(artifact: "1.4.2");
  final instances = [
    for (final (host, _) in realms)
      realmInstance(host, host: host, state: running),
  ];
  return TopologyScenario(
    services: [
      for (final (host, servers) in realms) ...[
        add(host),
        for (final server in servers) add(server),
      ],
      for (final host in idle) add(host),
      for (final (name, role) in others)
        add(
          name,
          role: skir.ServiceRole.createCustom(name: role, version: "1.0.0"),
        ),
    ],
    topology: topologySnapshot(
      hosts: [
        for (final (host, servers) in realms)
          for (final name in [host, ...servers])
            paperHost(name, engines: const ["paper"]),
        for (final host in idle) paperHost(host, engines: const ["paper"]),
      ],
      realms: instances,
      engines: [
        for (final (index, (_, servers)) in realms.indexed)
          for (final server in servers)
            engineInstance(
              server,
              realm: instances[index],
              host: server,
              state: running,
            ),
      ],
    ),
  );
}

/// [scenario] after a new server connected and got an engine for its first
/// realm.
TopologyScenario withNewServer(TopologyScenario scenario, int number) {
  final topology = scenario.topology;
  final name = "new_server_$number";
  return TopologyScenario(
    services: [
      ...scenario.services,
      service(
        name,
        organization: acme.organizationId,
        createdAt: DateTime.utc(2026, 12).add(Duration(days: number)),
      ),
    ],
    topology: topologySnapshot(
      hosts: [
        ...topology.hosts,
        paperHost(name, engines: const ["paper"]),
      ],
      realms: [...topology.realms],
      engines: [
        ...topology.engines,
        engineInstance(
          name,
          realm: topology.realms.first,
          host: name,
          state: childRuntimeState(status: skir.ChildRuntimeStatus.staging),
        ),
      ],
    ),
  );
}

/// [scenario] with its last engine in [status].
TopologyScenario withEngine(
  TopologyScenario scenario,
  skir.ChildRuntimeStatus status,
) {
  final engines = [...scenario.topology.engines];
  if (engines.isEmpty) return scenario;
  engines.last =
      (engines.last.toMutable()
            ..state = childRuntimeState(status: status, artifact: "1.4.2"))
          .toFrozen();
  return TopologyScenario(
    services: scenario.services,
    topology: topologySnapshot(
      hosts: [...scenario.topology.hosts],
      realms: [...scenario.topology.realms],
      engines: engines,
    ),
  );
}

/// [scenario] after the host of its first engine lost its connection, or found
/// it again.
TopologyScenario withServerToggled(TopologyScenario scenario) {
  final topology = scenario.topology;
  final host = topology.hosts.firstWhere(
    (host) => host.hostId == topology.engines.first.ownerHost.id,
  );
  return TopologyScenario(
    topology: topology,
    services: [
      for (final service in scenario.services)
        if (service.serviceId != host.serviceId)
          service
        else
          (service.toMutable()
                ..state = skir.ServiceState(
                  status: service.state?.status == skir.ServiceStatus.online
                      ? skir.ServiceStatus.offline
                      : skir.ServiceStatus.online,
                  lastSeen: DateTime.now(),
                ))
              .toFrozen(),
    ],
  );
}
