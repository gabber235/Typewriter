import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _unbindSubject = "cloud.to.user.ada.organization.acme.services.unbind";

// Made for each test: a service counts as connected for two minutes after it
// was last seen, and a slow run of this file takes longer than that.
skir.Service get _paper => service(
  "paper_eu",
  organization: acme.organizationId,
  createdAt: DateTime.utc(2026, 8, 20),
);

skir.Service get _discord => service(
  "discord",
  name: "discord_bridge",
  role: skir.ServiceRole.createCustom(name: "discord", version: "1.0.0"),
  organization: acme.organizationId,
  createdAt: DateTime.utc(2026, 8, 20),
);

final _host = paperHost(
  "paper_eu",
  revision: 2,
  engines: ["paper"],
  state: hostRuntimeState(updatedAt: DateTime.utc(2026, 8, 20)),
);

final _realm = realmInstance(
  "adventure",
  host: "paper_eu",
  hostName: "paper_eu",
  version: "^1",
  revision: 3,
  state: childRuntimeState(updatedAt: DateTime.utc(2026, 8, 20)),
);

final _topology = topologySnapshot(
  hosts: [_host],
  realms: [_realm],
  engines: [
    engineInstance(
      "paper_eu",
      realm: _realm,
      revision: 4,
      state: childRuntimeState(updatedAt: DateTime.utc(2026, 8, 20)),
    ),
  ],
);

void main() {
  test("Realm navigation opens the Realm by its own id", () {
    final route = realmNavigationRoute(
      skir.recordId("organization:test"),
      skir.recordId("realm:adventure"),
    );

    expect(route.rawPathParams["organizationId"], "test");
    expect(route.initialChildren!.single.rawPathParams["realmId"], "adventure");
  });

  testWidgets("the graph shows every custom service and topology resource", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);

    expect(
      panel.services.cards,
      unorderedEquals([
        "Discord service, Discord Bridge, Connected",
        "Paper host, Paper Eu, Online",
        "Realm, Paper Eu, Running",
        "Engine, Paper, Running",
      ]),
    );
  });

  testWidgets("a healthy organization asks for no attention", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);

    expect(find.textContaining("attention"), findsNothing);
    expect(panel.container.read(selectionProvider), isEmpty);
  });

  testWidgets("what runs well says nothing", (tester) async {
    await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);

    for (final word in ["Online", "Running", "Connected"]) {
      expect(find.text(word), findsNothing);
    }
  });

  testWidgets("a card tells once what it has in common with what runs on it", (
    tester,
  ) async {
    final failed = childRuntimeState(status: skir.ChildRuntimeStatus.failed);
    final realm = realmInstance("main", host: "both", state: failed);
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(
        services: [
          for (final name in ["both", "engine"])
            service(name, organization: acme.organizationId),
        ],
        topology: topologySnapshot(
          hosts: [
            paperHost(
              "both",
              state: hostRuntimeState(status: skir.HostRuntimeStatus.failed),
            ),
            paperHost("engine"),
          ],
          realms: [realm],
          engines: [
            engineInstance(
              "engine",
              realm: realm,
              host: "engine",
              state: failed,
            ),
          ],
        ),
      ),
    ]);

    expect(
      find.descendant(of: find.byType(Graph), matching: find.text("Failed")),
      findsNWidgets(2),
    );
    expect(panel.services.statusOf("Realm", "Main"), "Failed");
    await tester.tap(find.text("2 need attention"));
    await panel.settle();
    expect(
      panel.container.read(selectionProvider).single,
      isA<ServiceHostIdentifier>(),
    );
  });

  testWidgets("every press goes to the next thing that needs attention, also "
      "to one that is not on screen", (tester) async {
    final names = [for (var i = 0; i < 40; i++) "server_$i"];
    final realm = realmInstance("main", host: "server_0");
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(
        services: [
          for (final (age, name) in names.indexed)
            service(
              name,
              organization: acme.organizationId,
              createdAt: DateTime.utc(2026, 1, 1, 0, age),
            ),
        ],
        topology: topologySnapshot(
          hosts: [for (final name in names) paperHost(name)],
          realms: [realm],
          engines: [
            for (final name in names.skip(1))
              engineInstance(
                name,
                realm: realm,
                host: name,
                state: childRuntimeState(
                  status: name == "server_1" || name == "server_39"
                      ? skir.ChildRuntimeStatus.failed
                      : skir.ChildRuntimeStatus.active,
                ),
              ),
          ],
        ),
      ),
    ]);

    for (final name in ["server_1", "server_39", "server_1"]) {
      await tester.tap(find.text("2 need attention"));
      await panel.settle();

      final id = "engine:$name";
      expect(SelectableScope.primaryFocusedId()?.id, id);
      expect(panel.container.read(selectionProvider).single.id, id);
      final graph = tester.getRect(find.byType(Graph));
      final node = tester.getRect(find.byKey(Key(id)));
      expect(
        graph.contains(node.topLeft) && graph.contains(node.bottomRight),
        isTrue,
        reason: "$name is on screen",
      );
    }
  });

  testWidgets("the direction keys walk from a host through what it runs", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);
    await panel.services.card("Paper host", "Paper Eu").select();

    String? focused() => SelectableScope.primaryFocusedId()?.id;
    for (final (key, there) in [
      (LogicalKeyboardKey.arrowDown, "realm:adventure"),
      (LogicalKeyboardKey.keyJ, "engine:paper_eu"),
      (LogicalKeyboardKey.arrowUp, "realm:adventure"),
      (LogicalKeyboardKey.arrowRight, "discord"),
    ]) {
      await tester.sendKeyEvent(key);
      await panel.settle();
      expect(focused(), there);
    }
  });

  testWidgets("nothing asks for attention while the services still load", (
    tester,
  ) async {
    await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(services: null, topology: _topology),
    ], settle: false);
    // The shapes keep moving, so this never settles.
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(find.byType(ServicesSample), findsOneWidget);
    expect(find.textContaining("attention"), findsNothing);
  });

  testWidgets("opening the inspector leaves the graph where it was", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);
    final before = panel.services.card("Paper host", "Paper Eu").rect;
    final width = tester.getSize(find.byType(Graph)).width;

    await panel.services.card("Paper host", "Paper Eu").select();

    expect(tester.getSize(find.byType(Graph)).width, lessThan(width));
    expect(
      (panel.services.card("Paper host", "Paper Eu").rect.topLeft -
              before.topLeft)
          .distance,
      lessThan(0.5),
    );
  });

  testWidgets("runtimes stay visible when their host is gone", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(
        services: [_discord],
        topology: topologySnapshot(
          realms: [..._topology.realms],
          engines: [..._topology.engines],
        ),
      ),
    ]);

    expect(
      panel.services.cards,
      unorderedEquals([
        "Discord service, Discord Bridge, Connected",
        "Realm, Paper Eu, Host offline",
        "Engine, Paper, Host offline",
      ]),
    );
  });

  testWidgets("a selected host shows its identity, connection, capabilities "
      "and configuration", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);

    await panel.services.card("Paper host", "Paper Eu").select();

    for (final label in [
      "Name",
      "CONNECTION",
      "Connected",
      "Version",
      "Entry point",
      "Realm hosting",
      "Supported engines",
      "RUNTIME HEALTH",
      "Host a Realm",
      "Run an execution engine",
    ]) {
      expect(panel.shows(label), isTrue, reason: "The inspector shows $label");
    }
    for (final label in ["Assigned Realm", "Message"]) {
      expect(panel.shows(label), isFalse, reason: "$label stays hidden");
    }
    expect(panel.inspector.operations, ["Unlink"]);

    expect(panel.inspector.isChecked("Host a Realm"), isTrue);
    await panel.inspector.toggle("Host a Realm");

    expect(panel.inspector.isChecked("Host a Realm"), isFalse);
    expect(panel.shows("Assigned Realm"), isTrue);
  });

  testWidgets("a selected custom service offers Unlink and no Open", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);

    await panel.services.card("Discord service", "Discord Bridge").select();

    expect(panel.inspector.operations, ["Unlink"]);
  });

  for (final isDark in [false, true]) {
    final theme = isDark ? "dark" : "light";

    testWidgets("the $theme Unlink menu entry reads as a warning", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        servicesBackend(services: [_discord]),
        if (isDark) dark,
      ]);

      await panel.services
          .card("Discord service", "Discord Bridge")
          .contextMenu();

      // The inspector behind the menu offers the same operation.
      Finder inMenu(Finder entry) =>
          find.descendant(of: find.byType(ContextMenuRegion), matching: entry);
      final label = inMenu(find.text("Unlink"));
      for (final highlighted in [false, true]) {
        if (highlighted) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }
        final element = tester.element(label);
        var background = element.colors.surfaceRaised;
        element.visitAncestorElements((ancestor) {
          final widget = ancestor.widget;
          if (widget is! DecoratedBox ||
              (widget.decoration as BoxDecoration).color == null) {
            return true;
          }
          background = Color.alphaBlend(
            (widget.decoration as BoxDecoration).color ?? background,
            background,
          );
          return false;
        });
        expect(background != element.colors.surfaceRaised, highlighted);

        final ink = tester
            .renderObject<RenderParagraph>(label)
            .text
            .style!
            .color!;
        expect(wcagContrast(ink, background), greaterThanOrEqualTo(4.5));
        expect(
          ink,
          element.colors.contentWarning.readableOn(background, contrast: 4.7),
        );
        final icon = tester.element(inMenu(find.byIcon(Icons.link_off)));
        expect(IconTheme.of(icon).color, ink);
      }
    });

    testWidgets("a $theme host message uses the theme's danger text", (
      tester,
    ) async {
      const message = "Connection to the service timed out.";
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        servicesBackend(
          services: [_paper],
          topology: topologySnapshot(
            hosts: [
              paperHost(
                "paper_eu",
                state: hostRuntimeState(
                  status: skir.HostRuntimeStatus.failed,
                  message: message,
                ),
              ),
            ],
          ),
        ),
        if (isDark) dark,
      ]);

      await panel.services.card("Paper host", "Paper Eu").select();

      expect(
        tester.paragraphOf(message).text.style?.color,
        isSameColorAs(
          tester.element(find.text("RUNTIME HEALTH")).colors.contentDanger,
        ),
      );
    });
  }

  testWidgets("Unlink in the inspector removes the service", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);
    panel.world.nats.registerHandler(
      _unbindSubject,
      (_) => skir.UnbindServiceResponse.serializer.toBytes(
        skir.UnbindServiceResponse.createSuccess(),
      ),
    );
    await panel.services.card("Discord service", "Discord Bridge").select();

    await panel.inspector.holdOperation("Unlink");

    await panel.eventually(
      () => expect(
        panel.services.cards,
        isNot(contains(startsWith("Discord service"))),
      ),
    );
  });

  testWidgets("holding the unlink keys removes the selected service", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);
    panel.world.nats.registerHandler(
      _unbindSubject,
      (_) => skir.UnbindServiceResponse.serializer.toBytes(
        skir.UnbindServiceResponse.createSuccess(),
      ),
    );
    await panel.services.card("Discord service", "Discord Bridge").select();

    final primary = isApple
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(primary);
    await tester.holdKey(LogicalKeyboardKey.backspace);
    await tester.sendKeyUpEvent(primary);

    await panel.eventually(
      () => expect(
        panel.services.cards,
        isNot(contains(startsWith("Discord service"))),
      ),
    );
  });

  testWidgets("holding Unlink in the action row removes the service", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);
    panel.world.nats.registerHandler(
      _unbindSubject,
      (_) => skir.UnbindServiceResponse.serializer.toBytes(
        skir.UnbindServiceResponse.createSuccess(),
      ),
    );
    await panel.services.card("Discord service", "Discord Bridge").select();

    await tester.hold(
      find.descendant(
        of: find.byType(ActionRow),
        matching: find.text("Unlink"),
      ),
    );

    await panel.eventually(
      () => expect(
        panel.services.cards,
        isNot(contains(startsWith("Discord service"))),
      ),
    );
  });

  testWidgets("a rejected Unlink keeps the service and tells the author", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);
    panel.world.nats.registerHandler(
      _unbindSubject,
      (_) => skir.UnbindServiceResponse.serializer.toBytes(
        skir.UnbindServiceResponse.createServiceNotFoundError(),
      ),
    );
    await panel.services.card("Discord service", "Discord Bridge").select();

    await panel.inspector.holdOperation("Unlink");

    expect(panel.shows("Could not unlink Discord Bridge"), isTrue);
    expect(panel.shows("404: Service not found"), isTrue);
    expect(panel.shows("1 not saved"), isTrue);
    expect(
      panel.container
          .read(canonicalServicesProvider)
          .requireValue
          .map((service) => service.name),
      contains("discord_bridge"),
    );
  });

  testWidgets("an unbind of two where one refuses says so", (tester) async {
    final voice = service(
      "voice",
      name: "voice_bridge",
      role: skir.ServiceRole.createCustom(name: "voice", version: "1.0.0"),
      organization: acme.organizationId,
      createdAt: DateTime.utc(2026, 8, 20),
    );
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_discord, voice]),
    ]);
    panel.world.nats.registerHandler(_unbindSubject, (payload) {
      final request = skir.UnbindServiceRequest.serializer.fromBytes(payload);
      if (request.serviceId == _discord.serviceId.id) {
        return skir.UnbindServiceResponse.serializer.toBytes(
          skir.UnbindServiceResponse.createServiceNotFoundError(),
        );
      }
      return skir.UnbindServiceResponse.serializer.toBytes(
        skir.UnbindServiceResponse.createSuccess(),
      );
    });
    await panel.selectAll([
      ServiceIdentifier(_discord.serviceId),
      ServiceIdentifier(voice.serviceId),
    ]);

    await panel.inspector.holdOperation("Unlink (2)");

    expect(panel.shows("Could not unlink 1 of 2 items"), isTrue);
    expect(panel.shows("Discord Bridge"), isTrue);
    expect(panel.shows("404: Service not found"), isTrue);
    expect(panel.container.read(selectionProvider), [
      ServiceIdentifier(_discord.serviceId),
    ]);
  });

  testWidgets("a selected engine groups health and placement details", (
    tester,
  ) async {
    final attention = childRuntimeState(
      message: "Deployment needs attention",
      updatedAt: DateTime.utc(2026, 8, 20),
    );
    final realm = (_realm.toMutable()..state = attention).toFrozen();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(
        services: [_paper, _discord],
        topology: topologySnapshot(
          hosts: [_host],
          realms: [realm],
          engines: [
            engineInstance(
              "paper_eu",
              realm: realm,
              revision: 4,
              state: attention,
            ),
          ],
        ),
      ),
    ]);

    await panel.services.card("Engine", "Paper").select();

    for (final label in [
      "Owner host",
      "Target",
      "STATUS",
      "Artifact",
      "Assigned Realm",
      "Message",
      "Deployment needs attention",
    ]) {
      expect(panel.shows(label), isTrue, reason: "The inspector shows $label");
    }
    double left(String label) => tester.getTopLeft(find.text(label)).dx;
    for (final label in ["Artifact", "Updated"]) {
      expect(left(label), closeTo(left("STATUS"), 0.01));
    }
    for (final label in ["Owner host", "Target"]) {
      expect(left(label), closeTo(left("ASSIGNMENT"), 0.01));
    }
  });

  testWidgets("a Realm on an offline host reads offline and offers no "
      "Open", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(
        services: [
          service(
            "paper_eu",
            organization: acme.organizationId,
            createdAt: DateTime.utc(2026, 8, 20),
            status: skir.ServiceStatus.offline,
          ),
          _discord,
        ],
        topology: _topology,
      ),
    ]);

    expect(panel.services.statusOf("Realm", "Paper Eu"), "Host offline");
    await panel.services.card("Realm", "Paper Eu").select();

    expect(panel.shows("Open"), isFalse);
  });

  testWidgets("leaving the services page while its projections restart "
      "fails nothing", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(services: [_paper, _discord], topology: _topology),
    ]);

    await panel.follow(const IndexRoute());

    expect(panel.path, "/");
    expect(tester.takeException(), isNull);
  });
}
