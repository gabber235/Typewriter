import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final desktop = TargetPlatformVariant.only(TargetPlatform.macOS);
  final touch = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets("the closed field is one compact line that opens into an inset "
      "query and aligned choices", (tester) async {
    final panel = await SearchInputScenario().show(tester);
    final field = tester._field;
    expect(field.height, 36);

    await panel.searchInput.open();

    // 6 inset, 34 query, 6 gap, three choices of 36 with gaps of 4, 6 inset.
    expect(tester._field.height, 168);
    expect(tester._field.width, field.width);
    expect(tester._field.top, field.top);
    final rows = tester._rows;
    expect([for (final row in rows) row.height], everyElement(36));
    expect(rows[1].top - rows[0].bottom, 4);
    expect(rows.first.left - tester._field.left, 6);
    expect(tester._field.right - rows.first.right, 6);
    expect(tester._field.bottom - rows.last.bottom, 6);
    expect(find.byType(Divider), findsNothing);
  }, variant: desktop);

  testWidgets("the query stands on one line with its icons", (tester) async {
    final panel = await SearchInputScenario().show(tester);
    await panel.searchInput.open();

    final icon = tester.getCenter(find.byIcon(Icons.search_rounded)).dy;
    expect(tester.getCenter(find.byType(EditableText)).dy, closeTo(icon, 0.5));
    expect(
      tester.getCenter(find.byIcon(Icons.keyboard_arrow_down_rounded)).dy,
      closeTo(icon, 0.5),
    );
  }, variant: desktop);

  testWidgets("opening and closing glide without a jump", (tester) async {
    final panel = await SearchInputScenario().show(tester, motion: true);
    final closed = tester._field;

    await tester.tap(panel.searchInput.summaryButton);
    final opening = await tester._heights();
    expect(opening.first, closeTo(closed.height, 1));
    expect(opening.last, 168);
    expect(opening._largestStep, lessThan(32));
    expect(opening._isRising, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    final closing = await tester._heights();
    expect(closing.last, closed.height);
    expect(closing._largestStep, lessThan(32));
    expect(closing.reversed.toList()._isRising, isTrue);
    expect(tester._field, closed);
  }, variant: desktop);

  testWidgets("the query takes typing at once while the field still opens", (
    tester,
  ) async {
    final panel = await SearchInputScenario().show(tester, motion: true);
    await tester.tap(panel.searchInput.summaryButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(tester._field.height, lessThan(168));
    expect(panel.searchInput.query.isFocused, isTrue);
  }, variant: desktop);

  testWidgets("the saved value and query never paint over each other", (
    tester,
  ) async {
    final panel = await SearchInputScenario().show(tester, motion: true);
    await tester.tap(panel.searchInput.summaryButton);
    await tester.pump();

    double opacity(Finder child) {
      final fades = tester.widgetList<FadeTransition>(
        find.ancestor(of: child, matching: find.byType(FadeTransition)),
      );
      return fades.fold(1.0, (alpha, fade) => alpha * fade.opacity.value);
    }

    // Both layers occupy the same space during the transition.
    final summary = find.byKey(const ValueKey("authored_search_summary"));
    final query = find.byType(PaletteQuery);
    expect(summary, findsOneWidget);
    expect(query, findsOneWidget);
    for (var frame = 0; frame < 32; frame++) {
      await tester.pump(const Duration(milliseconds: 8));
      if (summary.evaluate().isNotEmpty && query.evaluate().isNotEmpty) {
        expect(opacity(summary) * opacity(query), 0);
      }
    }
    await panel.settle();
  }, variant: desktop);

  testWidgets("an interrupted open turns around where it is, and reopening "
      "gives the query the keyboard again", (tester) async {
    final fixture = SearchInputScenario();
    final panel = await fixture.show(tester, motion: true);
    await tester.tap(panel.searchInput.summaryButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final halfway = tester._field.height;
    expect(halfway, inExclusiveRange(41, 167));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tester._field.height, closeTo(halfway, 1));
    await tester.pump(const Duration(milliseconds: 48));
    final returning = tester._field.height;
    expect(returning, lessThan(halfway));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester._field.height, closeTo(returning, 1));
    await panel.settle();
    expect(tester._field.height, 168);
    expect(panel.searchInput.query.isFocused, isTrue);
    expect(fixture.writes, isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: desktop);

  testWidgets("closing never outlines the query on its way out", (
    tester,
  ) async {
    final panel = await SearchInputScenario().show(tester, motion: true);
    await panel.searchInput.open();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final outlines = find.descendant(
        of: find.byType(PaletteQuery),
        matching: find.byWidgetPredicate(
          (widget) => widget is FocusHighlight && widget.type != FocusType.none,
        ),
      );
      expect(outlines, findsNothing);
    }
    await panel.settle();
  }, variant: desktop);

  testWidgets("reduced motion opens and closes at once", (tester) async {
    tester.reduceMotion();
    final panel = await SearchInputScenario().show(tester);

    await tester.tap(panel.searchInput.summaryButton);
    await tester.pump();
    expect(tester._field.height, 168);

    // The keys follow the focus, which arrives after the frame that opens it.
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tester._field.height, 36);
    await panel.settle();
  }, variant: desktop);

  testWidgets("choices above keep the query still at the bottom edge", (
    tester,
  ) async {
    final fixture = SearchInputScenario();
    fixture.control =
        (fixture.control.toMutable()..popupSide = skir.PopupSide.above)
            .toFrozen();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();

    expect(tester._field.height, 168);
    expect(
      tester._rows.last.bottom,
      lessThan(panel.searchInput.query.rect.top),
    );
    expect(tester._rows.first.top - tester._field.top, 6);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    final closing = await tester._heights();
    expect(closing._largestStep, lessThan(32));
    expect(closing.last, 36);
  }, variant: desktop);

  testWidgets("clearing the query keeps the search open and focused", (
    tester,
  ) async {
    final fixture = SearchInputScenario();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    expect(find.byTooltip("Clear search"), findsNothing);

    await panel.searchInput.query.type("Ma");
    await panel.settle();
    await panel.tapOn(find.byTooltip("Clear search"));

    expect(panel.searchInput.query.value, "");
    expect(panel.searchInput.query.isFocused, isTrue);
    expect(find.byTooltip("Clear search"), findsNothing);
    expect(fixture.writes, isEmpty);
  }, variant: desktop);

  testWidgets("the chevron closes the search and keeps the value", (
    tester,
  ) async {
    final fixture = SearchInputScenario();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    await panel.press(LogicalKeyboardKey.arrowDown);

    await panel.tapOn(find.byTooltip("Close picker"));

    expect(panel.searchInput.query.exists, isFalse);
    expect(panel.searchInput.summary.isFocused, isTrue);
    expect(find.text("Book"), findsOneWidget);
    expect(fixture.writes, isEmpty);
  }, variant: desktop);

  testWidgets("a read only field shows a lock instead of a chevron", (
    tester,
  ) async {
    final panel = await SearchInputScenario(readOnly: true).show(tester);

    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(panel.shows("Read only"), isTrue);
    expect(panel.shows("Book"), isTrue);
  }, variant: desktop);

  testWidgets("no choices take one short message", (tester) async {
    final fixture = SearchInputScenario()
      ..control = staticSearchControl(
        target: skir.BindingRef(
          bindingId: SearchInputScenario.target,
          path: editorRootPath,
        ),
        choices: const {},
      );
    final panel = await fixture.show(tester);
    await panel.searchInput.open();

    expect(panel.shows("No results found"), isTrue);
    expect(tester._field.height, lessThan(110));
  }, variant: desktop);

  testWidgets("several choices show how many are selected while open", (
    tester,
  ) async {
    final scenario = CollectionEditorScenario(
      empty: true,
      transformLayout: (_) => presentationNode(
        "search",
        skir.PresentationElement.wrapSearchInput(
          staticSearchControl(
            target: skir.BindingRef(
              bindingId: configuredValueBindingId,
              path: CollectionEditorScenario.entriesPath,
            ),
            listType: skir.TypeDefinitionId(
              typeId: skir.TypeId.createQualified(
                namespace: "collection.fixture",
                name: "TextList",
              ),
              revision: 1,
            ),
            label: "Rewards",
            choices: {
              for (final name in ["Book", "Map", "Star"])
                name: skir.DataValue.wrapStringValue(name),
            },
          ),
        ),
      ),
    );
    addTearDown(scenario.dispose);
    final panel = await tester.showComponent(
      Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: CollectionEditorScenarioView(scenario: scenario),
          ),
        ),
      ),
    );
    await panel.tapOn(panel.searchInput.summaryButton);
    for (final name in ["Book", "Star"]) {
      await tester.tapAt(tester.getCenter(find.text(name)));
      await panel.settle();
    }

    expect(find.text("2 selected"), findsOneWidget);
  }, variant: desktop);

  testWidgets("touch keeps comfortable targets", (tester) async {
    final panel = await SearchInputScenario().show(tester);
    expect(tester._field.height, greaterThanOrEqualTo(48));

    await panel.searchInput.open();
    expect([
      for (final row in tester._rows) row.height,
    ], everyElement(greaterThanOrEqualTo(48)));
    expect(
      tester.getSize(find.byTooltip("Close picker")).height,
      greaterThanOrEqualTo(44),
    );
  }, variant: touch);

  testWidgets("a resource choice keeps the room its icon needs", (
    tester,
  ) async {
    final panel = await SearchInputScenario(resources: true).show(tester);
    await panel.searchInput.open();
    expect([
      for (final row in tester._rows) row.height,
    ], everyElement(greaterThanOrEqualTo(52)));
  }, variant: desktop);

  testWidgets("large text grows the field, query and choices", (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final panel = await SearchInputScenario().show(tester, width: 240);
    expect(tester._field.height, greaterThanOrEqualTo(48));
    // The label above it wraps, so the middle of both is not on the field.
    await tester.tapAt(tester._field.center);
    await panel.settle();
    await panel.searchInput.query.type("Ma");
    await panel.settle();
    expect(tester._rows.first.height, greaterThan(44));
    expect(tester.takeException(), isNull);
  }, variant: desktop);
}

extension on WidgetTester {
  /// The field without its label. It has no semantics of its own, so it is
  /// read from the surface that paints it.
  Rect get _field => getRect(
    find
        .descendant(
          of: find.byType(PortableSearchInput),
          matching: find.byType(Material),
        )
        .first,
  );

  List<Rect> get _rows => [
    for (final row in find.byType(SearchResultCard).evaluate())
      getRect(find.byWidget(row.widget)),
  ];

  /// The height of the field in every frame of the next 600 milliseconds.
  Future<List<double>> _heights() async {
    await pump();
    final heights = [_field.height];
    for (var frame = 0; frame < 38; frame++) {
      await pump(const Duration(milliseconds: 16));
      heights.add(_field.height);
    }
    return heights;
  }
}

extension on List<double> {
  double get _largestStep =>
      [for (var i = 1; i < length; i++) (this[i] - this[i - 1]).abs()]
          .reduce(max);

  bool get _isRising =>
      [for (var i = 1; i < length; i++) this[i] - this[i - 1] >= -0.01]
          .every((rises) => rises);
}
