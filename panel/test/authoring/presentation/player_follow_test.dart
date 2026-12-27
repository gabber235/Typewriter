import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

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

  Future<void> follow(PanelDriver panel, String player) async {
    await choose(panel, player);
    await panel.tapOn(followButton("Follow what $player selects"));
  }

  testWidgets("choosing a player asks nothing of them", (tester) async {
    final panel = await openRealm(tester);

    await choose(panel, "Steve");

    expect(find.text("Steve"), findsOneWidget);
    expect(panel.world.requireEngines.invited, isEmpty);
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
    await panel.tapOn(followButton("Follow what Steve selects"));
    expect(panel.world.requireEngines.invited, hasLength(1));
  });

  testWidgets("a pane follows only once the player accepts", (tester) async {
    final panel = await openRealm(tester);
    final home = panel.path;
    await follow(panel, "Steve");

    expect(followButton(RegExp("Waiting until the player")), findsOneWidget);
    panel.world.requireEngines.pick("Steve", resource);
    await panel.settle();
    expect(panel.path, home);

    panel.world.requireEngines.accept("Steve");
    await panel.settle();
    panel.world.requireEngines.pick("Steve", resource);
    await panel.eventually(() => expect(panel.path, isNot(home)));
    await panel.settle();
  });

  testWidgets(
    "a lost final update is recovered on renewal without another pick",
    (tester) async {
      final panel = await openRealm(tester);
      await follow(panel, "Steve");
      final engines = panel.world.requireEngines..accept("Steve");
      await panel.settle();
      engines
        ..loseNextChange = true
        ..stopSharing("Steve");
      await panel.settle();
      expect(followButton(RegExp("Opening what")), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await panel.eventually(
        () => expect(followButton("Follow what Steve selects"), findsOneWidget),
      );
      expect(engines.invited, hasLength(1));
    },
  );

  testWidgets("a pick cannot navigate the pane that replaces the follower", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    await follow(panel, "Steve");
    final engines = panel.world.requireEngines..accept("Steve");
    await panel.settle();
    final scope = panel.world.requireRealm.scope;
    final navigation = panel.container.read(realmSurfaceNavigationProvider);
    final opened = navigation.open(scope, resource);
    await panel.settle();
    await opened;
    final replacement = panel.path;
    engines.pick("Steve", skir.ResourceId(value: zebra.bookId.value));
    await panel.settle();
    expect(panel.path, replacement);
    expect(followButton("Follow what Steve selects"), findsOneWidget);
    await panel.tapOn(followButton("Follow what Steve selects"));
    expect(engines.invited, hasLength(1));
    engines.pick("Steve", skir.ResourceId(value: zebra.bookId.value));
    await panel.eventually(() => expect(panel.path, isNot(replacement)));
    await panel.settle();
  });

  testWidgets("a pick from the previous player cannot navigate this pane", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    final home = panel.path;
    await follow(panel, "Steve");
    final engines = panel.world.requireEngines..accept("Steve");
    await panel.settle();

    await choose(panel, "Alex");
    engines.pick("Steve", resource);
    await panel.settle();
    expect(panel.path, home);
    expect(followButton("Follow what Alex selects"), findsOneWidget);
    await choose(panel, "Steve");
    expect(panel.path, home);
  });

  testWidgets("changing players retires a pending invitation", (tester) async {
    final panel = await openRealm(tester);
    await follow(panel, "Steve");
    await choose(panel, "Alex");
    expect(followButton("Follow what Alex selects"), findsOneWidget);

    panel.world.requireEngines.accept("Steve");
    await panel.settle();
    await choose(panel, "Steve");
    expect(followButton("Follow what Steve selects"), findsOneWidget);
    await panel.tapOn(followButton("Follow what Steve selects"));
    expect(panel.world.requireEngines.invited, hasLength(2));
  });

  testWidgets("clearing the player stops following in this pane", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    await follow(panel, "Steve");
    panel.world.requireEngines.accept("Steve");
    await panel.settle();

    await panel.tapOn(find.byType(PlayerSelector));
    await panel.tapOn(find.widgetWithText(MenuRow, "Choose nobody"));
    expect(
      find.descendant(of: find.byType(XRayCard), matching: find.byType(Button)),
      findsNothing,
    );
    await choose(panel, "Steve");
    expect(followButton("Follow what Steve selects"), findsOneWidget);
  });

  testWidgets("what another player selects opens nothing", (tester) async {
    final panel = await openRealm(tester);
    final home = panel.path;
    await follow(panel, "Steve");
    panel.world.requireEngines.accept("Steve");
    await panel.settle();

    panel.world.requireEngines.pick("Alex", resource);
    await panel.settle();

    expect(panel.path, home);
  });

  testWidgets("a selection during an outage does not open afterwards, "
      "and the follow continues", (tester) async {
    final panel = await openRealm(tester);
    final engines = panel.world.requireEngines;
    final home = panel.path;
    await follow(panel, "Steve");
    engines.accept("Steve");
    await panel.settle();

    panel.world.nats.disconnect();
    await panel.settle();
    engines.pick("Steve", resource);
    panel.world.nats.reconnect();
    await tester.pump(const Duration(seconds: 3));
    await panel.eventually(
      () => expect(
        followButton(RegExp("Opening what the player selects")),
        findsOneWidget,
      ),
    );
    expect(panel.path, home);
    expect(engines.invited, hasLength(1));

    engines.pick("Steve", resource);
    await panel.eventually(() => expect(panel.path, isNot(home)));
    await panel.settle();
  });

  testWidgets("a player who stops sharing ends the follow and says why", (
    tester,
  ) async {
    final panel = await openRealm(tester);
    await follow(panel, "Steve");
    panel.world.requireEngines
      ..accept("Steve")
      ..stopSharing("Steve");
    await panel.settle();

    expect(
      followButton(RegExp("Steve stopped sharing.*try again")),
      findsOneWidget,
    );
  });

  testWidgets(
    "a player who reconnects is chosen again and has to be asked again",
    (tester) async {
      final panel = await openRealm(tester);
      final engines = panel.world.requireEngines;
      await follow(panel, "Steve");
      engines
        ..accept("Steve")
        ..leave("Steve")
        ..join("Steve");
      await panel.settle();

      expect(find.text("Steve"), findsOneWidget);
      expect(engines.invited, hasLength(1));
      final home = panel.path;
      engines.pick("Steve", resource);
      await panel.settle();
      expect(panel.path, home);

      await panel.tapOn(followButton(RegExp("Steve left.*try again")));
      expect(engines.invited, hasLength(2));
      expect(followButton(RegExp("Waiting until the player")), findsOneWidget);
    },
  );

  testWidgets("a new tab starts with the player the user last chose, "
      "without asking that player anything", (tester) async {
    final panel = await openRealm(tester, remembered: "Steve");

    expect(find.text("Steve"), findsOneWidget);
    expect(followButton("Follow what Steve selects"), findsOneWidget);
    expect(panel.world.requireEngines.invited, isEmpty);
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
    await panel.pressShifted(LogicalKeyboardKey.keyF);

    expect(panel.world.requireEngines.invited, hasLength(1));
    expect(followButton(RegExp("Waiting until the player")), findsOneWidget);
    await panel.pressShifted(LogicalKeyboardKey.keyF);
    expect(followButton("Follow what Alex selects"), findsOneWidget);
  });
}
