import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/organizations/search/presentation/app_bar_palette.stories.dart";
import "package:widgetbook_workspace/stories/shared/search/presentation/palette/palette.stories.dart";

import "support/stories.dart";

void main() {
  setUpAll(loadStoryFonts);

  testWidgets("a ready source lists its results once the search answers", (
    tester,
  ) async {
    final panel = await tester.pumpStory(paletteUseCase);

    expect(panel.search.result("Story book").isShown, isTrue);
    expect(panel.search.result("Quest").isShown, isTrue);
  });

  testWidgets("a failing source tells the user the search failed", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      paletteUseCase,
      knobs: {"Results": "Search failed"},
    );

    expect(panel.shows("Search source failed"), isTrue);
  });

  testWidgets("a source without data shows no results", (tester) async {
    final panel = await tester.pumpStory(
      paletteUseCase,
      knobs: {"Results": "Nothing found"},
    );

    expect(panel.search.result("Story book").isShown, isFalse);
  });

  testWidgets("a changed order waits, and asking for it keeps the query and "
      "the results that match it", (tester) async {
    final panel = await tester.pumpStory(
      paletteRealmUseCase,
      knobs: {"Resources": "Order changes"},
    );
    await panel.queryBar.type("quest");
    await tester.runStory(duration: searchOrderChangesAfter);
    expect(_count(tester), "8");
    final moved = panel.search.result("Zzyzx Road quest");
    final before = moved.rect.top;

    await panel.tapOn(find.widgetWithText(TextButton, searchNewOrderLabel));

    expect(find.text(searchNewOrderLabel), findsNothing);
    expect(_count(tester), "8");
    expect(panel.queryBar.text, "quest");
    expect(moved.rect.top, greaterThan(before));
  });

  testWidgets("more resources than are loaded count in full", (tester) async {
    final panel = await tester.pumpStory(
      paletteRealmUseCase,
      knobs: {"Resources": "More than is loaded"},
    );
    await panel.queryBar.type("quest");
    await tester.runStory(duration: const Duration(seconds: 3));

    expect(_count(tester), "240");
  });

  group("the sample data", () {
    /// What the short list in the place of the results offers.
    List<String> choices(WidgetTester tester) => [
      for (final list in tester.widgetList<PaletteChoiceList>(
        find.byType(PaletteChoiceList),
      ))
        for (final choice in list.choices.items) choice.title,
    ];

    Future<void> answer(WidgetTester tester) =>
        tester.runStory(duration: const Duration(seconds: 2));

    testWidgets("shows eight filters, and finds the ninth by typing in "
        "More", (tester) async {
      final panel = await tester.pumpStory(paletteUseCase);
      for (final shown in [
        "kind:",
        "in:",
        "page:",
        "type:",
        "category:",
        "tag:",
        "name:",
        "speaker:",
        "More",
      ]) {
        expect(
          find.descendant(
            of: find.byType(PaletteFilters),
            matching: find.text(shown),
          ),
          findsOne,
          reason: shown,
        );
      }
      expect(find.text("chapter:"), findsNothing);

      await tester.tapInStory(find.text("More"));
      await panel.queryBar.type("chap");
      await tester.runStory();
      await tester.pressInStory(LogicalKeyboardKey.enter);
      await answer(tester);

      expect(panel.queryBar.text, "chapter:");
      expect(choices(tester), ["harbour", "quests"]);
    });

    for (final (key, value, found, hidden) in [
      ("kind:", "book", "Story book", "Quest"),
      ("in:", "Coastal Tales", "The lighthouse", "Arrival"),
      ("page:", "Market", "Market chatter", "Ferry bell"),
      ("type:", "Teleport", "Return to the pier", "Ferry bell"),
      ("category:", "World", "Ferry bell", "Return to the pier"),
      ("tag:", "Quest", "A missing map", "Welcome to the village"),
      ("name:", "Ferry bell", "Ferry bell", "Before the last ferry"),
      ("speaker:", "Jonas", "A missing map", "Follow the trail"),
      ("chapter:", "harbour", "Arrival", "Nightfall"),
    ]) {
      testWidgets("$key suggests $value, which narrows the results", (
        tester,
      ) async {
        final panel = await tester.pumpStory(paletteUseCase);
        await panel.queryBar.type("$key${value.substring(0, 3)}");
        await answer(tester);
        expect(choices(tester), contains(value));

        await tester.tapInStory(
          find.descendant(
            of: find.byType(PaletteChoiceList),
            matching: find.text(value),
          ),
        );
        await answer(tester);

        expect(panel.queryBar.text, startsWith(key));
        expect(panel.search.result(found).isShown, isTrue);
        expect(panel.search.result(hidden).isShown, isFalse);
      });
    }

    testWidgets("suggests only values that fit the other filters", (
      tester,
    ) async {
      final panel = await tester.pumpStory(paletteUseCase);
      await panel.queryBar.type("speaker:Jonas page:");
      await answer(tester);

      expect(choices(tester), ["Nightfall", "Quest journal"]);
    });

    testWidgets("is narrowed by the initial query at once", (tester) async {
      final panel = await tester.pumpStory(
        paletteUseCase,
        knobs: {"Initial query": "ferry"},
      );

      expect(panel.search.result("Ferry bell").isShown, isTrue);
      expect(panel.search.result("Story book").isShown, isFalse);
    });

    testWidgets("offers more than opening an entry, by keyboard and pointer", (
      tester,
    ) async {
      final panel = await tester.pumpStory(paletteUseCase);
      await panel.queryBar.type("ferry bell");
      await answer(tester);
      List<String> entry() => panel.search.result("Ferry bell").lines;
      expect(entry(), contains("Play sound on Nightfall"));

      await tester.pressInStory(LogicalKeyboardKey.tab);
      expect(choices(tester), ["Open", "Move to page", "Copy name"]);
      await tester.pressInStory(LogicalKeyboardKey.arrowDown);
      await tester.pressInStory(LogicalKeyboardKey.enter);
      await panel.queryBar.type("arrival");
      await answer(tester);
      await tester.pressInStory(LogicalKeyboardKey.enter);
      await answer(tester);
      expect(panel.queryBar.text, "ferry bell");
      expect(entry(), contains("Play sound on Arrival"));

      await tester.pressInStory(
        LogicalKeyboardKey.keyM,
        primary: true,
        shift: true,
      );
      expect(panel.search.result("Market").isShown, isTrue);
      await tester.pressInStory(LogicalKeyboardKey.escape);
      expect(entry(), contains("Play sound on Arrival"));

      await tester.tapInStory(find.widgetWithText(TextButton, "Move to page"));
      await tester.tapAt(panel.search.result("Market").rect.center);
      await answer(tester);
      expect(entry(), contains("Play sound on Market"));
      await tester.runStory(duration: const Duration(seconds: 4));
    });
  });

  group("the filters by keyboard", () {
    Future<void> tab(WidgetTester tester, {bool back = false}) =>
        tester.pressInStory(LogicalKeyboardKey.tab, shift: back);

    testWidgets("come before the query, where Tab shows the actions", (
      tester,
    ) async {
      final panel = await tester.pumpStory(paletteUseCase);

      for (final filter in [
        "More",
        "speaker:",
        "name:",
        "tag:",
        "category:",
        "type:",
        "page:",
        "in:",
        "kind:",
        "Close",
      ]) {
        await tab(tester, back: true);
        expect(panel.hasFocusOn(filter), isTrue, reason: filter);
      }
      for (var step = 0; step < 9; step++) {
        await tab(tester);
      }
      expect(panel.hasFocusOn("More"), isTrue);
      await tab(tester);
      expect(panel.queryBar.isFocused, isTrue);

      await tab(tester);
      expect(find.byType(PaletteChoiceList), findsOne);
      await tester.pressInStory(LogicalKeyboardKey.escape);
      expect(find.byType(PaletteChoiceList), findsNothing);
      expect(panel.queryBar.isFocused, isTrue);
    });

    testWidgets("stay in reach when the window becomes small", (tester) async {
      final panel = await tester.pumpStory(paletteUseCase);
      tester.view.physicalSize = const Size(340, 600);
      await tester.runStory();
      expect(panel.queryBar.isFocused, isTrue);

      for (final filter in ["More", "page:", "in:", "kind:", "Close"]) {
        await tab(tester, back: true);
        expect(panel.hasFocusOn(filter), isTrue, reason: filter);
      }
      for (var step = 0; step < 5; step++) {
        await tab(tester);
      }
      expect(panel.queryBar.isFocused, isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets("pick one from More and return to the query", (tester) async {
      final panel = await tester.pumpStory(paletteUseCase);
      await tab(tester, back: true);
      await tester.pressInStory(LogicalKeyboardKey.enter);
      expect(panel.queryBar.isFocused, isTrue);
      await panel.queryBar.type("chap");
      await tester.runStory();
      await tester.pressInStory(LogicalKeyboardKey.enter);

      expect(panel.queryBar.text, "chapter:");
      expect(panel.queryBar.isFocused, isTrue);
      await tester.runStory(duration: const Duration(seconds: 2));
      await tester.pressInStory(LogicalKeyboardKey.enter);
      expect(panel.queryBar.text, "chapter:harbour ");
    });

    testWidgets("return to the query with Escape before it closes", (
      tester,
    ) async {
      final panel = await tester.pumpStory(paletteUseCase);
      await tab(tester, back: true);
      await tester.pressInStory(LogicalKeyboardKey.escape);
      expect(find.byType(PaletteContent), findsOne);
      expect(panel.queryBar.isFocused, isTrue);
      await tester.pressInStory(LogicalKeyboardKey.escape);
      expect(find.byType(PaletteContent), findsNothing);
    });

    testWidgets("are reached the same way in the app bar, and Tab goes round", (
      tester,
    ) async {
      final panel = await tester.pumpStory(
        appBarPaletteUseCase,
        knobs: {"Open": "false"},
      );
      await tester.pressInStory(LogicalKeyboardKey.keyK, primary: true);
      await tester.runStory();
      await tab(tester, back: true);
      expect(panel.hasFocusOn("track:"), isTrue);
      await tab(tester);
      expect(panel.queryBar.isFocused, isTrue);

      var steps = 0;
      do {
        await tab(tester);
        steps++;
      } while (!panel.queryBar.isFocused && steps < 60);
      expect(steps, inInclusiveRange(10, 59));
    });
  });

  for (final window in ["Desktop", "Phone", "Small phone"]) {
    testWidgets("the open palette fits the window: $window", (tester) async {
      final panel = await tester.pumpStory(
        appBarPaletteUseCase,
        knobs: {"Window": window, "Open": "false"},
      );
      await tester.pressInStory(LogicalKeyboardKey.keyK, primary: true);
      expect(find.byType(PaletteContent), findsOne);
      for (final query in ["e", "type:", "zzz"]) {
        await panel.queryBar.type(query);
        await tester.runStory();
        expect(tester.takeException(), isNull, reason: query);
        expect(panel.queryBar.text, query);
      }
      await tester.pressInStory(LogicalKeyboardKey.escape);
      expect(find.byType(PaletteContent), findsNothing);
    });
  }

  testWidgets("the results of a Realm take the room of nine rows, and a "
      "single one takes less", (tester) async {
    final panel = await tester.pumpStory(paletteRealmUseCase);
    final results = find.byType(PaletteContent);
    final many = tester.getSize(results).height;
    expect(many, greaterThan(500));

    await panel.queryBar.type("no such resource");
    await tester.runStory();
    expect(tester.getSize(results).height, lessThan(many / 3));
  });
}

/// How many results the only group says it has.
String? _count(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(SearchTreeSectionHeader),
        matching: find.byType(Text),
      ),
    )
    .map((text) => text.data)
    .singleWhere((text) => int.tryParse(text ?? "") != null);
