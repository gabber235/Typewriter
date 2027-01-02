import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/main.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

import "support/stories.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  setUpAll(loadStoryFonts);

  /// Opens the story at [path] in the catalog a person uses, since it builds a
  /// story again more often than a test of its own would.
  Future<void> openStory(WidgetTester tester, String path) async {
    keepOffline();
    tester.view
      ..physicalSize = const Size(1800, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const TypewriterWidgetbook());
    await tester.runStory();
    await tester.binding.handlePushRoute(
      Uri(path: "/", queryParameters: {"path": path}).toString(),
    );
    await tester.runStory(duration: const Duration(seconds: 2));
  }

  World world(WidgetTester tester) =>
      tester.widget<PanelStage>(find.byType(PanelStage)).world;

  Finder state(String name) => find.descendant(
    of: find.byType(Switchboard),
    matching: find.widgetWithText(ToggleChip, name),
  );

  bool chosen(WidgetTester tester, String name) =>
      tester.widget<ToggleChip>(state(name)).selected;

  const connecting = "signing-in/sign-in-and-connect/connecting-to-typewriter";

  /// Whether a person sees what belongs to each state the panel can go to while
  /// it is there. Who already reads that Typewriter can't be reached keeps that
  /// page while it is lost, since it tries again either way.
  final help = find.byType(ConnectionHelp);
  final lost = find.byWidgetPredicate(
    (widget) => widget is ConnectionLost && widget.lost,
  );
  final shows = <String, bool Function()>{
    "Connected": () =>
        find.byType(OrganizationSelector).evaluate().isNotEmpty &&
        help.evaluate().isEmpty &&
        lost.evaluate().isEmpty,
    "Connection lost": () =>
        lost.evaluate().isNotEmpty ||
        find.text("Typewriter can't be reached").evaluate().isNotEmpty,
    "Can't be reached": () =>
        find.text("Typewriter can't be reached").evaluate().isNotEmpty,
    "Sign in again": () => find.text("Sign in again").evaluate().isNotEmpty,
  };

  /// Gives every attempt the time it takes to fail or to work.
  Future<void> settle(WidgetTester tester, String reason) async {
    for (var frame = 0; frame < 320; frame++) {
      await tester.pump(_frame);
      expect(tester.takeException(), isNull, reason: reason);
      expect(find.byType(ErrorWidget), findsNothing, reason: reason);
    }
  }

  testWidgets("a panel that is there goes from every state to every other one "
      "in the same world", (tester) async {
    await openStory(tester, connecting);
    await settle(tester, "starting");
    final start = world(tester);

    final changes = [
      for (final from in shows.keys)
        for (final to in shows.keys)
          if (from != to) (from, to),
    ];
    for (final (from, to) in Cases.now.of(changes, short: 5)) {
      await tester.tap(state(from));
      await settle(tester, "$from to $to");
      await tester.tap(state(to));
      await settle(tester, "$from to $to");
      expect(chosen(tester, to), isTrue, reason: "$from to $to");
      expect(shows[to]!(), isTrue, reason: "$from to $to");
      expect(world(tester), same(start), reason: "$from to $to");
    }
  });

  testWidgets("a panel without its server stays failed until the server is "
      "back", (tester) async {
    await openStory(tester, connecting);
    await settle(tester, "starting");
    await tester.tap(state("Can't be reached"));
    // It tried a few times by then.
    await tester.runStory(duration: const Duration(seconds: 15));
    expect(chosen(tester, "Can't be reached"), isTrue);
    expect(shows["Can't be reached"]!(), isTrue);

    await tester.tap(state("Connected"));
    // The attempt that was due in this very frame.
    unawaited(world(tester).container.read(natsProvider.notifier).retry());
    await settle(tester, "the server is back");
    expect(shows["Connected"]!(), isTrue);
  });

  testWidgets("the connecting story goes through all of its states", (
    tester,
  ) async {
    await openStory(tester, connecting);
    final names = tester.widget<Switchboard>(find.byType(Switchboard)).states;
    for (final name in [...names, names.first]) {
      await tester.ensureVisible(state(name));
      await tester.tap(state(name));
      await tester.runStory(duration: const Duration(seconds: 5));
      expect(tester.takeException(), isNull, reason: name);
      expect(chosen(tester, name), isTrue, reason: name);
    }
  });

  testWidgets("the people story selects one thing after another", (
    tester,
  ) async {
    await openStory(tester, "organization/people/people-page");
    // With a second scope, either one updates the other's widgets during a
    // build.
    final container = world(tester).container;
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is UncontrolledProviderScope &&
            widget.container == container,
      ),
      findsOneWidget,
    );
    final names = tester.widget<Switchboard>(find.byType(Switchboard)).states;
    for (final name in [...names, names.first]) {
      await tester.ensureVisible(state(name));
      await tester.tap(state(name));
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(_frame);
        expect(tester.takeException(), isNull, reason: name);
      }
      expect(chosen(tester, name), isTrue, reason: name);
    }
  });

  testWidgets("the yes of a team comes in on the invite page, every time", (
    tester,
  ) async {
    await openStory(tester, "organization/organizations/invite-link");
    Future<void> press(Finder button) async {
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.runStory(duration: const Duration(seconds: 4));
      expect(tester.takeException(), isNull);
    }

    for (var time = 0; time < 2; time++) {
      await press(state("Asks first"));
      await press(find.text("Accept the invite"));
      await press(find.widgetWithText(ToggleChip, "They say yes"));
      expect(find.text("Go to Night Market"), findsOneWidget);
    }
  });
}
