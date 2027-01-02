import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  final atlas = book("Atlas");
  final zebra = book("Zebra");
  final resource = skir.ResourceId(value: atlas.bookId.value);

  Future<PanelDriver> openRealm(
    WidgetTester tester, {
    List<String> players = const ["Steve", "Alex"],
    String? remembered,
  }) {
    // The light of the X-ray never rests otherwise.
    tester.reduceMotion();
    return tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [atlas, zebra]),
      playersOnline(players),
      if (remembered != null) remembersPlayer(remembered),
    ]);
  }

  skir.PrincipalId playerNamed(PanelDriver panel, String name) => panel
      .container
      .read(onlinePlayersProvider(panel.world.requireRealm.scope))
      .requireValue
      .firstWhere((player) => player.name == name)
      .session
      .protagonist;

  Finder followButton(Pattern message) => find.descendant(
    of: find.byType(XRayCard),
    matching: find.tooltip(message),
  );

  Finder selectorLabel(String text) => find.descendant(
    of: find.byType(PlayerSelector),
    matching: find.text(text),
  );

  Future<void> choose(PanelDriver panel, String player) async {
    await panel.tapOn(find.byType(PlayerSelector));
    await panel.tapOn(find.widgetWithText(MenuRow, player));
  }

  final on = followButton(RegExp("Opening what the player selects"));

  testWidgets("choosing a player turns the X-ray on", (tester) async {
    final panel = await openRealm(tester);
    final home = panel.path;

    await choose(panel, "Steve");
    expect(find.text("Steve"), findsOneWidget);
    expect(on, findsOneWidget);

    panel.world.requireEngines.pick("Steve", resource);
    await panel.eventually(() => expect(panel.path, isNot(home)));
    await panel.settle();
    expect(on, findsOneWidget, reason: "the next page keeps following");
  });

  testWidgets("a stopped X-ray stays off, also for the next player", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final engines = panel.world.requireEngines;
    await choose(panel, "Steve");
    await panel.tapOn(on);
    expect(followButton("Follow what Steve selects"), findsOneWidget);

    final scope = panel.world.requireRealm.scope;
    final opened = panel.container
        .read(realmSurfaceNavigationProvider)
        .open(scope, resource);
    await panel.settle();
    await opened;
    final page = panel.path;
    engines.pick("Steve", skir.ResourceId(value: zebra.bookId.value));
    await panel.settle();
    expect(panel.path, page);

    await choose(panel, "Alex");
    expect(followButton("Follow what Alex selects"), findsOneWidget);
    await panel.tapOn(followButton("Follow what Alex selects"));
    expect(on, findsOneWidget);
  });

  testWidgets("an X-ray that is on goes on with the next player", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final engines = panel.world.requireEngines;
    await choose(panel, "Steve");
    // The engine tells what changed a moment after it answers.
    engines.changesAfter = const Duration(milliseconds: 40);
    await choose(panel, "Alex");
    await panel.settle();
    expect(on, findsOneWidget);
    expect(engines.followed, hasLength(2));
  });

  testWidgets("choosing a player after nobody turns the X-ray on again", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    await choose(panel, "Steve");
    await panel.tapOn(on);
    await panel.tapOn(find.byType(PlayerSelector));
    await panel.tapOn(find.widgetWithText(MenuRow, "Choose nobody"));
    await choose(panel, "Steve");
    expect(on, findsOneWidget);
  });

  testWidgets("a phone chooses and follows a player from its menu", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [atlas]),
      playersOnline(const ["Steve"]),
      window(const Size(420, 900)),
    ]);
    await panel.tapOn(find.byTooltip("Open navigation"));

    await choose(panel, "Steve");
    expect(panel.world.requireEngines.followed, hasLength(1));
  });

  testWidgets(
    "a lost final update is recovered on renewal without another pick",
    (tester) async {
      final panel = await openRealm(tester);
      await choose(panel, "Steve");
      final engines = panel.world.requireEngines
        ..loseNextChange = true
        ..silence("Steve");
      await panel.settle();
      expect(on, findsOneWidget);
      expect(engines.followed, hasLength(1));
      await tester.pump(const Duration(seconds: 11));
      await panel.eventually(() => expect(engines.followed, hasLength(2)));
      await panel.settle();
      expect(on, findsOneWidget);
    },
  );

  testWidgets("only the page that is open follows", (tester) async {
    final panel = await openRealm(tester);
    await choose(panel, "Steve");
    final engines = panel.world.requireEngines;
    final scope = panel.world.requireRealm.scope;
    final opened = panel.container
        .read(realmSurfaceNavigationProvider)
        .open(scope, resource);
    await panel.settle();
    await opened;
    final replacement = panel.path;
    engines.pick("Steve", skir.ResourceId(value: zebra.bookId.value));
    await panel.eventually(() => expect(panel.path, isNot(replacement)));
    await panel.settle();
  });

  testWidgets("going back to a page before it left keeps the X-ray on", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [atlas, zebra]),
      playersOnline(const ["Steve"]),
      remembersPlayer("Steve"),
    ]);
    final scope = panel.world.requireRealm.scope;
    Future<void> pass(Duration time) async {
      for (var gone = Duration.zero; gone < time; gone += _frame) {
        await tester.pump(_frame);
      }
    }

    for (final book in [atlas, zebra, atlas]) {
      unawaited(
        panel.container
            .read(realmSurfaceNavigationProvider)
            .open(scope, skir.ResourceId(value: book.bookId.value)),
      );
      await pass(const Duration(milliseconds: 60));
    }
    await pass(const Duration(seconds: 2));

    expect(
      panel.container.read(playerFollowProvider(scope)).status,
      PlayerFollowStatus.following,
    );
  });

  testWidgets("a pick from the previous player cannot navigate this pane", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final home = panel.path;
    await choose(panel, "Steve");
    await choose(panel, "Alex");
    panel.world.requireEngines.pick("Steve", resource);
    await panel.settle();
    expect(panel.path, home);
  });

  testWidgets("clearing the player stops following in this pane", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final home = panel.path;
    await choose(panel, "Steve");

    await panel.tapOn(find.byType(PlayerSelector));
    await panel.tapOn(find.widgetWithText(MenuRow, "Choose nobody"));
    expect(
      find.descendant(of: find.byType(XRayCard), matching: find.byType(Button)),
      findsNothing,
    );
    panel.world.requireEngines.pick("Steve", resource);
    await panel.settle();
    expect(panel.path, home);
  });

  testWidgets("a selection during an outage does not open afterwards, "
      "and the follow continues", (tester) async {
    final panel = await openRealm(tester);
    final engines = panel.world.requireEngines;
    final home = panel.path;
    await choose(panel, "Steve");

    panel.world.nats.disconnect();
    await panel.settle();
    engines.pick("Steve", resource);
    panel.world.nats.reconnect();
    await tester.pump(const Duration(seconds: 3));
    await panel.eventually(() => expect(on, findsOneWidget));
    await panel.settle();
    expect(panel.path, home);

    engines.pick("Steve", resource);
    await panel.eventually(() => expect(panel.path, isNot(home)));
    await panel.settle();
  });

  testWidgets("an open view asks nothing of a connection that is gone", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final engines = panel.world.requireEngines;
    final nats = panel.world.nats;
    Iterable<FakeNatsRequest> asked() => nats.connections
        .expand((connection) => connection.requests)
        .where((request) => request.subject.contains(".view.watch."));
    await choose(panel, "Steve");
    final open = engines.openViews;
    expect(open, isPositive);
    final before = asked().length;
    await tester.pump(const Duration(seconds: 10));
    expect(asked(), hasLength(before + open), reason: "each view renews");

    nats.move(
      const NatsReconnecting(
        NatsClientException(kind: NatsFailureKind.unavailable, message: ""),
      ),
    );
    final lost = asked().length;
    await tester.pump(const Duration(seconds: 25));
    expect(asked(), hasLength(lost));

    nats.reconnect();
    await panel.settle();
    final back = asked().length;
    await tester.pump(const Duration(seconds: 10));
    expect(asked().length, greaterThan(back));
    expect(on, findsOneWidget);
  });

  testWidgets("an action is not checked over a connection that is gone", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final nats = panel.world.nats;
    Iterable<FakeNatsRequest> asked() => nats.connections
        .expand((connection) => connection.requests)
        .where((request) => request.subject.contains(".event.emit"));
    final events = panel.container.listen(
      engineEventsProvider(panel.world.requireRealm.scope),
      (_, _) {},
    );
    final told = <ActionAvailability>[];
    final watching = events
        .read()
        .watch(skir.DataValue.wrapStringValue("wave"))
        .listen(told.add);
    await tester.pump(const Duration(seconds: 6));
    expect(asked(), isNotEmpty);

    nats.disconnect();
    final lost = asked().length;
    await tester.pump(const Duration(seconds: 12));
    expect(asked(), hasLength(lost));
    expect(
      told.last,
      const ActionAvailability.unavailable("No game server can be reached"),
    );

    nats.reconnect();
    await tester.pump(const Duration(seconds: 1));
    expect(asked().length, greaterThan(lost));
    unawaited(watching.cancel());
    events.close();
    await panel.settle();
  });

  testWidgets("a player nothing can be heard of says why", (tester) async {
    final panel = await openRealm(tester);
    await choose(panel, "Steve");
    final engines = panel.world.requireEngines
      ..silence("Steve", reason: "Their server has no tool to select with.");
    await panel.settle();

    expect(find.text("X-ray does not work here"), findsOneWidget);
    expect(engines.followed, hasLength(1), reason: "it does not keep trying");
    await panel.tapOn(followButton(RegExp("no tool.*try again")));
    expect(on, findsOneWidget);
  });

  testWidgets("a player who reconnects is followed again", (tester) async {
    final panel = await openRealm(tester);
    final home = panel.path;
    await choose(panel, "Steve");
    panel.world.requireEngines
      ..leave("Steve")
      ..join("Steve");
    await panel.settle();

    expect(on, findsOneWidget);
    panel.world.requireEngines.pick("Steve", resource);
    await panel.eventually(() => expect(panel.path, isNot(home)));
    await panel.settle();
  });

  testWidgets("a new tab follows the player the user last chose", (
    tester,
  ) async {
    await openRealm(tester, remembered: "Steve");

    expect(find.text("Steve"), findsOneWidget);
    expect(on, findsOneWidget);
  });

  testWidgets("a choice in another tab does not move the target of this one", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final engines = panel.world.requireEngines;
    await choose(panel, "Steve");
    expect(engines.remembered, playerNamed(panel, "Steve"));

    engines.remember("Alex");
    await panel.settle();
    expect(find.text("Steve"), findsOneWidget);

    await panel.tapOn(find.byType(PlayerSelector));
    await panel.tapOn(find.widgetWithText(MenuRow, "Choose nobody"));
    expect(selectorLabel("Choose a player"), findsOneWidget);
    expect(engines.remembered, isNull);

    engines.remember("Alex");
    await panel.settle();
    expect(selectorLabel("Choose a player"), findsOneWidget);
  });

  testWidgets("a remembered player with several connections needs a choice", (
    tester,
  ) async {
    final panel = await openRealm(
      tester,
      players: ["Steve"],
      remembered: "Steve",
    );
    final engines = panel.world.requireEngines
      ..join("Steve", engine: "paper-2");
    await panel.settle();

    expect(find.text("Choose a connection"), findsOneWidget);
    expect(
      find.descendant(of: find.byType(XRayCard), matching: find.byType(Button)),
      findsNothing,
    );

    await choose(panel, "On paper-2");
    expect(find.text("Steve"), findsOneWidget);

    // The other connection was not what the user chose.
    engines.leave("Steve");
    await panel.settle();
    expect(find.text("Not in the game"), findsOneWidget);
  });

  testWidgets("a remembered player who is not online is no target", (
    tester,
  ) async {
    final panel = await openRealm(
      tester,
      players: ["Alex"],
      remembered: "Steve",
    );
    expect(find.text("Not in the game"), findsOneWidget);

    panel.world.requireEngines.join("Steve");
    await panel.settle();
    expect(find.text("Steve"), findsOneWidget);
  });

  testWidgets("a missing player list is distinct from an empty one", (
    tester,
  ) async {
    final panel = await openRealm(tester, players: []);
    expect(selectorLabel("Nobody is online"), findsOneWidget);

    panel.world.requireEngines.failToRead(
      OnlinePlayer.type,
      "No producer",
      code: "no_producer",
    );
    await panel.settle();
    // The warning icon starts loading in the frame that shows the failure.
    await panel.settle();
    expect(selectorLabel("Nobody is online"), findsNothing);
  });

  testWidgets("a user who may not see the players is told so", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [atlas]),
      enginesRefuse,
    ]);

    expect(find.text("You may not see this"), findsOneWidget);
    expect(panel.world.requireEngines.openViews, 0);
  });

  testWidgets("a player is chosen and followed by keyboard alone", (
    tester,
  ) async {
    final panel = await openRealm(tester);

    await panel.pressShifted(LogicalKeyboardKey.keyT);
    tester.testTextInput.enterText("alex");
    await panel.settle();
    await panel.press(LogicalKeyboardKey.enter);
    expect(find.text("Alex"), findsOneWidget);
    expect(on, findsOneWidget);
    await panel.pressShifted(LogicalKeyboardKey.keyF);
    expect(followButton("Follow what Alex selects"), findsOneWidget);
    await panel.pressShifted(LogicalKeyboardKey.keyF);
    expect(on, findsOneWidget);
  });

  group("with a hundred players online", () {
    final many = [
      for (var i = 0; i < 100; i++) "Player${"$i".padLeft(2, "0")}",
    ];

    List<String> rows(WidgetTester tester) => [
      for (final row in tester.widgetList<MenuRow>(find.byType(MenuRow)))
        row.label,
    ];

    Future<void> search(PanelDriver panel, String text) async {
      await panel.tester.enterText(find.byType(EditableText).last, text);
      await panel.settle();
    }

    testWidgets("who was chosen before comes first, the last one on top", (
      tester,
    ) async {
      final panel = await openRealm(tester, players: many);
      for (final name in ["Player73", "Player41"]) {
        await panel.tapOn(find.byType(PlayerSelector));
        await search(panel, name);
        await panel.tapOn(find.widgetWithText(MenuRow, name));
      }
      await panel.tapOn(find.byType(PlayerSelector));

      expect(rows(tester).take(4), [
        "Player41",
        "Player73",
        "Choose nobody",
        "Player00",
      ]);
    });

    testWidgets("nobody moves while players join and leave", (tester) async {
      final panel = await openRealm(tester, players: many);
      await panel.tapOn(find.byType(PlayerSelector));
      final before = rows(tester);

      panel.world.requireEngines
        ..leave("Player01")
        ..join("Aaron");
      await panel.settle();

      expect(rows(tester), before);
      final left = find.widgetWithText(MenuRow, "Player01");
      expect(tester.widget<MenuRow>(left).enabled, isFalse);
      await search(panel, "aar");
      expect(rows(tester), ["Aaron"]);
    });

    testWidgets("who was chosen before and is offline says so", (tester) async {
      tester.reduceMotion();
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(books: [atlas]),
        playersOnline(many),
        choseBefore(const ["Steve", "Player12"]),
      ]);
      await panel.tapOn(find.byType(PlayerSelector));
      expect(rows(tester).take(3), ["Player12", "Steve", "Player00"]);
      expect(find.text("Offline"), findsOneWidget);
    });
  });

  group("the light over the panel", () {
    setUpAll(XRayLight.load);

    Future<PanelDriver> open(WidgetTester tester, {String? remembered}) =>
        tester.pumpPanel([
          signedIn(ada, organization: acme),
          realm(books: [atlas]),
          playersOnline(const ["Steve", "Alex"]),
          if (remembered != null) remembersPlayer(remembered),
        ], motion: true);

    /// Which way the light went, or null without one.
    Future<bool?> lightAfter(
      WidgetTester tester,
      Future<void> Function() act,
    ) async {
      bool? seen;
      await act();
      // Longer than the light takes.
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
        final playing = tester
            .widgetList<SnapshotWidget>(find.byType(SnapshotWidget))
            .map((widget) => widget.painter)
            .whereType<PlayingEffect>()
            .firstOrNull;
        seen ??= (playing?.effect as XRayLight?)?.on;
      }
      return seen;
    }

    testWidgets("goes out with the first player, and with each turn", (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byType(PlayerSelector));
      await tester.pump(const Duration(seconds: 1));
      Future<void> press(Finder finder) => tester.tap(finder);

      expect(
        await lightAfter(
          tester,
          () => press(find.widgetWithText(MenuRow, "Steve")),
        ),
        isTrue,
      );
      expect(await lightAfter(tester, () => press(on)), isFalse);
      expect(
        await lightAfter(
          tester,
          () => press(followButton("Follow what Steve selects")),
        ),
        isTrue,
      );

      await press(find.byType(PlayerSelector));
      await tester.pump(const Duration(seconds: 1));
      expect(
        await lightAfter(tester, () => press(find.text("Choose nobody"))),
        isFalse,
      );
    });

    testWidgets("stays away from an X-ray that was on already", (tester) async {
      late final PanelDriver panel;
      expect(
        await lightAfter(tester, () async {
          panel = await open(tester, remembered: "Steve");
        }),
        isNull,
      );
      expect(on, findsOneWidget);

      // The game loses the player and has them back.
      final engines = panel.world.requireEngines;
      expect(
        await lightAfter(tester, () async => engines.leave("Steve")),
        isNull,
      );
      expect(on, findsNothing);
      expect(
        await lightAfter(tester, () async => engines.join("Steve")),
        isNull,
      );
      expect(on, findsOneWidget);
    });
  });
}
