import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the app bar grows down over an unchanged workspace, and Escape "
      "puts both and the focus back", (tester) async {
    final panel = await tester._showRealm();
    final rested = tester.getRect(_workspace);
    final bar = tester.getRect(find.byType(CustomAppBarLayout));
    final focused = FocusManager.instance.primaryFocus;

    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    expect(panel.queryBar.isFocused, isTrue);
    final pushed = tester.getRect(_workspace);
    expect(pushed.top, greaterThan(rested.top + 60));
    expect(pushed.size, rested.size, reason: "pushed down, not squeezed");
    expect(panel.queryBar.rect.width, greaterThan(bar.width * 0.8));

    await panel.press(LogicalKeyboardKey.escape);
    expect(find.byType(PaletteContent), findsNothing);
    expect(tester.getRect(_workspace), rested);
    expect(FocusManager.instance.primaryFocus, focused);
  });

  for (final (system, controls, left, right) in [
    (TargetPlatform.macOS, {"taken": 78.0}, 78.0, 0.0),
    (
      TargetPlatform.windows,
      {
        "look": "square",
        "right": ["minimize", "maximize", "close"],
      },
      0.0,
      138.0,
    ),
  ]) {
    testWidgets(
      "the bar and the query leave room for the buttons of the window on "
      "${system.name}",
      (tester) async {
        const channel = MethodChannel("typewriter/window_bar");
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (_) async => controls,
        );
        addTearDown(WindowBar.prepare);
        await WindowBar.prepare();
        final panel = await tester._showRealm();
        final end = tester.getRect(find.byType(AppBarPalette)).right - right;
        expect(
          tester.getRect(find.byType(AppBarPlaces)).left,
          greaterThanOrEqualTo(left),
        );
        final bar = tester.getRect(find.byType(CustomAppBarLayout));
        expect(bar.right, lessThanOrEqualTo(end));
        expect(
          bar.center.dy,
          WindowBar.height / 2,
          reason: "in line with the buttons",
        );

        await panel.pressPrimary(LogicalKeyboardKey.keyK);
        expect(panel.queryBar.rect.left, greaterThanOrEqualTo(left));
        expect(panel.queryBar.rect.right, lessThanOrEqualTo(end));
      },
      variant: TargetPlatformVariant.only(system),
    );
  }

  testWidgets("the shortcuts at the bottom stay in place, tell what the keys "
      "do now and work by click", (tester) async {
    final panel = await tester._showRealm();
    final row = find.byType(ActionRow);
    final rested = tester.getRect(row);

    await panel.tapOn(find.byType(PrimarySearchButton));
    expect(tester.getRect(row).bottomRight, rested.bottomRight);
    expect(find.descendant(of: row, matching: find.text("Navigate")), findsOne);

    await tester.tap(
      find.descendant(of: row, matching: find.text("Close")),
      kind: PointerDeviceKind.mouse,
    );
    await panel.settle();
    expect(find.byType(PaletteContent), findsNothing);
    expect(tester.getRect(row).bottomRight, rested.bottomRight);
  });

  testWidgets("a click on the workspace closes the palette", (tester) async {
    final panel = await tester._showRealm();
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await tester.tapAt(tester.getRect(_workspace).topCenter.translate(0, 90));
    await panel.settle();
    expect(find.byType(PaletteContent), findsNothing);
  });

  testWidgets("the first frame may take long, the motion still starts at its "
      "beginning and builds nothing again", (tester) async {
    await tester._showRealm(motion: true);
    final rested = tester.getRect(_workspace).top;
    await tester.tap(find.byType(PrimarySearchButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getRect(_workspace).top, rested);

    // The answers of the first search come in meanwhile, so let them build.
    await tester.pump(const Duration(milliseconds: 1));
    final tops = <double>[];
    final rebuilt = await _rebuiltDuring(() async {
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        tops.add(tester.getRect(_workspace).top);
      }
    });
    expect(tops.last, greaterThan(rested));
    expect(tops, orderedEquals([...tops]..sort()));
    expect(
      rebuilt.where(
        (name) =>
            name == "InspectorScaffold" ||
            name == "CustomAppBarLayout" ||
            name.contains("AppBarItem"),
      ),
      isEmpty,
    );
    await tester.pumpAndSettle();
  });

  group("only what changed is built again when", () {
    Future<PanelDriver> open(WidgetTester tester) async {
      final panel = await tester._showRealm();
      await panel.pressPrimary(LogicalKeyboardKey.keyK);
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      expect(
        tester.widgetList(find.byType(SearchResultCard)).length,
        greaterThan(4),
      );
      return panel;
    }

    testWidgets("the mark moves to the next result", (tester) async {
      final panel = await open(tester);
      final rebuilt = await _rebuiltDuring(
        () => panel.press(LogicalKeyboardKey.arrowDown),
      );
      expect(rebuilt.where((name) => name == "SearchResultCard"), hasLength(2));
    });

    testWidgets("a letter is typed and its answer is not there yet", (
      tester,
    ) async {
      await open(tester);
      final rebuilt = await _rebuiltDuring(() async {
        tester.testTextInput.enterText("dragon");
        await tester.pump();
      });
      expect(rebuilt, contains("EditableText"));
      expect(
        rebuilt.where((name) => name == "SearchResultCard").length,
        lessThanOrEqualTo(1),
        reason: "only the mark can leave a result",
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    });
  });

  testWidgets("reduced motion opens in one step", (tester) async {
    tester.reduceMotion();
    final panel = await tester._showRealm();
    final rested = tester.getRect(_workspace).top;

    await tester.tap(find.byType(PrimarySearchButton));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(_workspace).top, greaterThan(rested + 60));
    await panel.settle();
  });

  group("in a Realm with books", () {
    final story = book("Story");
    final intro = page("Village", book: story);
    Future<PanelDriver> open(
      WidgetTester tester, {
      skir.ResourceId? from,
    }) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(books: [story], pages: [intro], tags: [tag("Village")]),
      ]);
      if (from != null) await panel.openSurface(from);
      await panel.pressPrimary(LogicalKeyboardKey.keyK);
      return panel;
    }

    testWidgets("a book that gets another name while the search is open is "
        "still the one it looks in", (tester) async {
      final panel = await open(tester, from: story.bookId);
      expect(panel.queryBar.filters, ["Book: Story"]);

      (await panel.world.openRealmEditing()).edit(
        label: "Rename",
        apply: (edit) => edit.set(
          authoredFieldLocation(story.bookId, ["title"]),
          skir.DataValue.wrapStringValue("Old notes"),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();

      expect(panel.queryBar.filters, ["Book: Old notes"]);
      expect(panel.shows("Village"), isTrue);
    });

    testWidgets("a page starts the search in its book, and what is elsewhere "
        "is one step away", (tester) async {
      final panel = await open(tester, from: intro.pageId);
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      expect(panel.queryBar.filters, ["Book: Story"]);
      expect(panel.queryBar.text, "");
      expect(panel.search.result("Village").isShown, isTrue);
      expect(panel.search.result(acme.name).isShown, isFalse);

      await panel.queryBar.type("acme");
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      expect(panel.shows("Nothing found with these filters."), isTrue);
      await panel.press(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      expect(panel.queryBar.filters, isEmpty);
      expect(panel.queryBar.text, "acme");
      expect(panel.search.result(acme.name).isShown, isTrue);
    });

    testWidgets("a type picked from the filters narrows the resources, and "
        "opening one goes there", (tester) async {
      final panel = await open(tester);
      await panel.queryBar.type("village");
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      expect(panel.search.result("Village").lines, isNotEmpty);

      await tester.tap(find.text("Type"), kind: PointerDeviceKind.mouse);
      await panel.settle();
      expect(panel.queryBar.text, "village type:");
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      await tester.tap(find.text("page").first, kind: PointerDeviceKind.mouse);
      await panel.settle();
      expect(panel.queryBar.filters, ["Type: page"]);
      expect(panel.queryBar.text, "village ");
      expect(panel.queryBar.isFocused, isTrue);
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();

      await panel.press(LogicalKeyboardKey.enter);
      await panel.eventually(
        () => expect(panel.path, endsWith("/resource/${intro.pageId.value}")),
      );
      expect(find.byType(PaletteContent), findsNothing);
    });

    testWidgets("creating a page asks for its book in the same palette, and "
        "Escape returns to the query", (tester) async {
      final panel = await open(tester);
      await panel.queryBar.type("type:page");
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      await panel.search.result("page").tap();

      expect(find.byType(PaletteContent), findsOne);
      expect(find.byType(PaletteQueryBar), findsOne);
      expect(find.byTooltip("Previous step"), findsOne);
      expect(panel.queryBar.text, "");
      expect(panel.search.result("Story").isShown, isTrue);

      await panel.press(LogicalKeyboardKey.escape);
      expect(panel.queryBar.filters, ["Type: page"]);
      expect(panel.queryBar.isFocused, isTrue);
      expect(panel.world.requireRealm.saves, isEmpty);
    });
  });

  testWidgets("an organization without an open Realm has the same palette", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada, organization: acme)]);
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    expect(find.byType(PaletteContent), findsOne);
    // The page behind the palette has a field too.
    final query = find.descendant(
      of: find.byType(PaletteQueryBar),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(query).focusNode.hasFocus, isTrue);
  });

  for (final width in [390.0, 320.0]) {
    testWidgets("on a phone $width wide with text twice as large the realm can "
        "still be switched while a person types", (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(tags: [tag("Red Dragon")]),
        unsavedWork,
        window(Size(width, 844)),
      ]);
      await panel.enterMode(const InsertMode());
      await panel.settle();
      expect(find.byType(ModeDisplayChip), findsOne);

      final selector = find.byType(RealmSelector);
      final mark = tester.getRect(
        find.descendant(of: selector, matching: find.byType(AnimatedContainer)),
      );
      // The places cut off what does not fit in them.
      final places = tester.getRect(find.byType(AppBarPlaces));
      final bar = tester.getRect(find.byType(AppBarPalette));
      expect(places.intersect(mark), mark, reason: "its mark is in view");
      expect(bar.intersect(mark), mark);

      await tester.tapAt(mark.center);
      await panel.settle();
      expect(find.byType(ChoiceMenu), findsOne);
    });
  }
}

final _workspace = find.byType(InspectorScaffold);

/// The types of the widgets that are built while [act] runs.
Future<List<String>> _rebuiltDuring(Future<void> Function() act) async {
  final rebuilt = <String>[];
  debugOnRebuildDirtyWidget = (element, _) =>
      rebuilt.add("${element.widget.runtimeType}");
  try {
    await act();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return rebuilt;
}

extension on WidgetTester {
  Future<PanelDriver> _showRealm({bool motion = false}) => pumpPanel([
    signedIn(ada, organization: acme),
    realm(tags: [tag("Red Dragon"), tag("Green Goblin")]),
  ], motion: motion);
}
