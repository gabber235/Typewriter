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

  const loading =
      "building-blocks/loading,-empty-and-error/loading,-page,-empty-and-failed";

  /// What a person reads in each state.
  final shows = {
    "Loading": find.byType(LoadingScreen),
    "Page": find.text("Accept"),
    "Empty": find.text("No join requests"),
    "Failed": find.text("Server unavailable"),
  };

  testWidgets("every state goes to every other one in the same world", (
    tester,
  ) async {
    await openStory(tester, loading);
    final start = world(tester);
    expect(chosen(tester, "Loading"), isTrue);

    for (final from in shows.keys) {
      for (final to in shows.keys) {
        if (from == to) continue;
        await tester.tap(state(from));
        await tester.runStory(duration: const Duration(milliseconds: 900));
        await tester.tap(state(to));
        for (var frame = 0; frame < 55; frame++) {
          await tester.pump(_frame);
          expect(tester.takeException(), isNull, reason: "$from to $to");
          expect(
            find.byType(ErrorWidget),
            findsNothing,
            reason: "$from to $to",
          );
        }
        expect(chosen(tester, to), isTrue, reason: "$from to $to");
        expect(shows[to], findsWidgets, reason: "$from to $to");
        expect(world(tester), same(start), reason: "$from to $to");
      }
    }
  });

  testWidgets("retry goes from failed over loading to the page", (
    tester,
  ) async {
    await openStory(tester, loading);
    await tester.tap(state("Failed"));
    await tester.runStory(duration: const Duration(seconds: 2));

    await tester.tap(find.text("Retry"));
    await tester.runStory();
    expect(chosen(tester, "Loading"), isTrue);

    await tester.runStory(duration: const Duration(seconds: 3));
    expect(chosen(tester, "Page"), isTrue);
    expect(shows["Page"], findsWidgets);
  });

  testWidgets("the server connection story goes through all of its states", (
    tester,
  ) async {
    await openStory(tester, "signing-in/connecting/server-connection");
    final start = world(tester);
    final names = tester.widget<Switchboard>(find.byType(Switchboard)).states;
    for (final name in [...names, names.first]) {
      await tester.tap(state(name));
      await tester.runStory();
      expect(tester.takeException(), isNull, reason: name);
      expect(chosen(tester, name), isTrue, reason: name);
      expect(world(tester), same(start), reason: name);
    }
  });
}
