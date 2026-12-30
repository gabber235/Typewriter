import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("resource results show the resource's appearance", (
    tester,
  ) async {
    final fixture = SearchInputScenario(resources: true);
    final panel = await fixture.show(tester);
    await panel.searchInput.open();

    for (final name in ["Book", "Map", "Star"]) {
      expect(find.text("Resource $name"), findsOneWidget);
    }
    // Resource icons carry no semantics of their own.
    expect(find.byType(ResourceIcon), findsNWidgets(3));
  });

  testWidgets("arrows pick a result and Enter uses it", (tester) async {
    final fixture = SearchInputScenario();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.arrowDown);
    expect(fixture.writes, isEmpty);
    await panel.press(LogicalKeyboardKey.enter);
    expect(fixture.value.authoredString, "Map");
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.searchInput.query.isFocused, isTrue);
  });

  testWidgets("focused summary survives a host refresh and reopens", (
    tester,
  ) async {
    final fixture = SearchInputScenario();
    final panel = await fixture.show(tester);
    await panel.press(LogicalKeyboardKey.tab);
    expect(panel.searchInput.summary.isFocused, isTrue);
    fixture.owner.value++;
    await panel.settle();
    expect(panel.searchInput.summary.isFocused, isTrue);
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.searchInput.query.isFocused, isTrue);
  });

  testWidgets("selection completion survives a host rebuild during writing", (
    tester,
  ) async {
    final fixture = SearchInputScenario(rebuildDuringWrite: true);
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    await tester.tapAt(tester.getCenter(find.text("Map")));
    await panel.settle();
    expect(fixture.value.authoredString, "Map");
    expect(panel.searchInput.query.exists, isFalse);
    expect(panel.searchInput.summary.isFocused, isTrue);
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.searchInput.query.exists, isTrue);
  });

  testWidgets("opening a focused summary transfers focus into inline search", (
    tester,
  ) async {
    final fixture = SearchInputScenario();
    final panel = await fixture.show(tester);
    await panel.press(LogicalKeyboardKey.tab);
    expect(panel.searchInput.summary.isFocused, isTrue);
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.searchInput.query.isFocused, isTrue);
    expect(fixture.writes, isEmpty);
  });

  testWidgets(
    "search expands inside the field and applies one explicit choice",
    (tester) async {
      final fixture = SearchInputScenario();
      final panel = await fixture.show(tester);
      final closed = tester.getTopLeft(find.text("Following field"));

      await panel.searchInput.open();
      final following = tester.getTopLeft(find.text("Following field"));
      expect(following.dy, greaterThan(closed.dy));
      // The results open inline, between the field and what follows it.
      expect(
        tester.getBottomLeft(find.text("Star")).dy,
        lessThan(following.dy),
      );
      expect(fixture.writes, isEmpty);
      await tester.tapAt(tester.getCenter(find.text("Map")));
      await panel.settle();

      expect(fixture.writes, [skir.DataValue.wrapStringValue("Map")]);
      expect(panel.searchInput.query.exists, isFalse);
      expect(tester.getTopLeft(find.text("Following field")), closed);
      expect(find.text("Map"), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    "keyboard browsing and cancel leave the authored value unchanged",
    (tester) async {
      final fixture = SearchInputScenario();
      final panel = await fixture.show(tester);
      await panel.searchInput.open();
      await panel.press(LogicalKeyboardKey.arrowDown);
      expect(fixture.writes, isEmpty);
      expect(panel.searchInput.highlighted, "Book");

      await panel.press(LogicalKeyboardKey.escape);
      expect(panel.searchInput.query.exists, isFalse);
      expect(fixture.value, skir.DataValue.wrapStringValue("Book"));
      expect(fixture.writes, isEmpty);

      await panel.searchInput.open();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await panel.press(LogicalKeyboardKey.arrowDown);
      await panel.press(LogicalKeyboardKey.enter);
      expect(fixture.writes, [skir.DataValue.wrapStringValue("Map")]);
      expect(panel.searchInput.query.exists, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets("a search with filters offers them under its query, and clearing "
      "takes them out too", (tester) async {
    final fixture = SearchInputScenario();
    final values =
        (fixture.control.provider as skir.SearchProvider_staticValuesWrapper)
            .value;
    fixture.control =
        (fixture.control.toMutable()
              ..provider = skir.SearchProvider.wrapStaticValues(
                (values.toMutable()
                      ..selectors = [
                        skir.SearchSelectorDefinition(
                          selectorId: "kind",
                          key: "kind:",
                          valueBinding: declareNamedBinding(
                            "kind",
                            textTemplate,
                          ),
                          values: skir.SearchSelectorValues.createEnumeration(
                            values: ["Item", "Place"],
                          ),
                          caseSensitive: false,
                          multiplicity: skir.SearchSelectorMultiplicity.single,
                          color: null,
                        ),
                      ])
                    .toFrozen(),
              ))
            .toFrozen();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();

    await panel.tapOn(find.text("Kind"));
    expect(find.text("Place"), findsOneWidget);
    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.queryBar.filters, ["Kind: Place"]);
    expect(panel.queryBar.isFocused, isTrue);
    expect(fixture.writes, isEmpty);

    await panel.tapOn(find.byTooltip("Clear search"));
    expect(panel.queryBar.filters, isEmpty);
    expect(panel.queryBar.isFocused, isTrue);
  });

  testWidgets("the query it starts with is replaced by typing", (tester) async {
    final fixture = SearchInputScenario();
    fixture.control =
        (fixture.control.toMutable()..initialQuery = textLiteral("Ma"))
            .toFrozen();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();

    expect(panel.queryBar.text, "Ma");
    expect(
      panel.queryBar.selection,
      const TextSelection(baseOffset: 0, extentOffset: 2),
    );
  });

  testWidgets("query and focus survive a host refresh", (tester) async {
    final fixture = SearchInputScenario();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    await panel.searchInput.query.type("Ma");
    fixture.owner.value++;
    await panel.settle();
    expect(panel.searchInput.query.value, "Ma");
    expect(panel.searchInput.query.isFocused, isTrue);
    expect(fixture.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a host refresh with the same values keeps a later range and the "
      "highlighted result", (tester) async {
    final candidates = <_Candidates>[];
    final fixture = SearchInputScenario(
      candidates: (_) {
        candidates.add(_Candidates());
        return candidates.last;
      },
    );
    fixture.control =
        (fixture.control.toMutable()
              ..provider = skir.SearchProvider.createRealmCallback(
                capabilityId: skir.CapabilityId(value: "candidates"),
                payload: textLiteral(""),
                key: _rowRead,
                result: skir.SearchResultMapping(
                  rowBinding: declareBinding(_rowBinding, textTemplate),
                  keyBinding: declareNamedBinding("key", textTemplate),
                  selectedValue: _rowRead,
                  label: _rowRead,
                  presentation: presentationText("result", _rowRead),
                ),
                selectors: const [],
              ))
            .toFrozen();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    await panel.searchInput.query.type("Row");
    await panel.settle();
    final list = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SearchTreeResults),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    // Once to the end of the first range, once to the end of the second.
    for (var jump = 0; jump < 2; jump++) {
      list.jumpTo(list.maxScrollExtent);
      await panel.settle();
    }
    await panel.press(LogicalKeyboardKey.arrowUp);
    expect(panel.searchInput.highlighted, "Row 149");

    fixture.owner.value++;
    await panel.settle();

    expect(panel.searchInput.query.value, "Row");
    expect(panel.searchInput.query.isFocused, isTrue);
    expect(panel.searchInput.highlighted, "Row 149");
    expect(candidates, hasLength(1));

    // A changed value is a new input: choosing must replace that value.
    fixture.value = skir.DataValue.wrapStringValue("Map");
    fixture.owner.value++;
    await panel.settle();
    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.enter);
    expect(fixture.writes, hasLength(1));
  });

  testWidgets(
    "outside click closes search without applying a highlighted result",
    (tester) async {
      final fixture = SearchInputScenario();
      final panel = await fixture.show(tester);
      await panel.searchInput.open();
      await panel.press(LogicalKeyboardKey.arrowDown);
      await tester.tapAt(tester.getCenter(find.text("Following field")));
      await panel.settle();
      expect(panel.searchInput.query.exists, isFalse);
      expect(fixture.writes, isEmpty);
    },
  );

  testWidgets(
    "multiple choices apply individually while the field stays open",
    (tester) async {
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
              listType: _scenarioList,
              label: "Icon identifier",
              placeholder: "Search icons",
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
      List<String?> entries() => [
        for (final item in scenario.value.authoredItems!)
          item.value.authoredString,
      ];
      await panel.tapOn(panel.searchInput.summaryButton);
      await tester.tapAt(tester.getCenter(find.text("Map")));
      await panel.settle();
      expect(entries(), ["Map"]);
      expect(panel.searchInput.query.exists, isTrue);
      await tester.tapAt(tester.getCenter(find.text("Star")));
      await panel.settle();
      expect(entries(), ["Map", "Star"]);
      await tester.tapAt(tester.getCenter(find.text("Map").last));
      await panel.settle();
      expect(entries(), ["Star"]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets("rejected selections remain open with feedback", (tester) async {
    final fixture = SearchInputScenario(reject: true);
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    await tester.tapAt(tester.getCenter(find.text("Map")));
    await panel.settle();
    expect(panel.shows("Selection is unavailable"), isTrue);
    expect(panel.searchInput.query.exists, isTrue);
    expect(fixture.writes, isEmpty);
    expect(fixture.value, skir.DataValue.wrapStringValue("Book"));
  });

  testWidgets(
    "a result has room for a finger on a touch device",
    (tester) async {
      final panel = await SearchInputScenario().show(tester);
      await panel.searchInput.open();

      final result = find.byType(SearchResultRow).first;
      expect(
        tester.getSize(result).height,
        defaultTargetPlatform == TargetPlatform.macOS ? 36 : 48,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.android,
    }),
  );

  testWidgets("custom values remain explicit choices", (tester) async {
    final fixture = SearchInputScenario();
    fixture.control =
        (fixture.control.toMutable()
              ..customValue = skir.ExpressionNode.createInput(
                binding: _queryBinding,
                path: editorRootPath,
              ))
            .toFrozen();
    final panel = await fixture.show(tester);
    await panel.searchInput.open();
    await panel.searchInput.query.type("Lantern");
    expect(fixture.writes, isEmpty);
    await panel.settle();
    await tester.ensureVisible(find.text("Use “Lantern”"));
    await panel.settle();
    await tester.tapAt(tester.getCenter(find.text("Use “Lantern”")));
    await panel.settle();
    expect(fixture.value, skir.DataValue.wrapStringValue("Lantern"));
    expect(panel.searchInput.query.exists, isFalse);
  });

  testWidgets("read only search keeps its summary without opening", (
    tester,
  ) async {
    final fixture = SearchInputScenario(readOnly: true);
    final panel = await fixture.show(tester);
    await panel.tapOn(panel.searchInput.summaryButton);
    expect(panel.searchInput.query.exists, isFalse);
    expect(fixture.writes, isEmpty);
  });

  testWidgets(
    "configured results fit a narrow inspector and retain appearance",
    (tester) async {
      final fixture = SearchInputScenario();
      fixture.control =
          (fixture.control.toMutable()
                ..popup =
                    (skir.PopupAppearance.mutable()
                          ..minimumWidth = numberLiteral(420)
                          ..maximumWidth = numberLiteral(480)
                          ..maximumExtent = numberLiteral(160)
                          ..padding = skir.PresentationInsets.wrapAll(6)
                          ..fill = skir.PresentationColor.wrapValue(
                            literalExpression(
                              skir.DataValue.wrapInteger("4278255360"),
                            ),
                          ))
                        .toFrozen())
              .toFrozen();
      final panel = await fixture.show(tester, width: 240);
      await panel.searchInput.open();
      // The result surface has no semantics of its own; its size and fill
      // are only reachable through the widget.
      expect(
        tester.getSize(find.byType(SearchTreeResults)).width,
        lessThanOrEqualTo(240),
      );
      expect(
        tester.getSize(find.byType(SearchTreeResults)).height,
        lessThanOrEqualTo(160),
      );
      expect(
        tester
            .widgetList<Material>(find.byType(Material))
            .any((m) => m.color == const Color(0xff00ff00)),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

/// The text list type [CollectionEditorScenario] stores its entries as.
final _scenarioList = skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(
    namespace: "collection.fixture",
    name: "TextList",
  ),
  revision: 1,
);

final _queryBinding = skir.ExpressionBindingId(value: "query");

final _rowBinding = skir.ExpressionBindingId(value: "row");
final _rowRead = inputExpression(_rowBinding);

/// 150 candidates named "Row 000" and on, whose ranges are held once asked for.
final class _Candidates extends ChangeNotifier implements PortableCandidates {
  static const _none = SearchRanges<skir.ResourceId>(
    size: 100,
    gapId: "candidates.gap",
    idOf: _idOf,
  );

  static String _idOf(skir.ResourceId candidate) => candidate.value;

  @override
  SearchRanges<skir.ResourceId> ranges = _none;
  @override
  bool get orderWaits => false;
  @override
  bool get reading => false;
  @override
  String? get failure => null;
  @override
  bool get lostAccess => false;

  void _hold(int range) => ranges = ranges.withRange(range, [
    for (var row = range * 100; row < min(150, (range + 1) * 100); row++)
      skir.ResourceId(value: "Row ${"$row".padLeft(3, "0")}"),
  ], total: 150);

  @override
  void search(String text) {
    ranges = _none;
    _hold(0);
    notifyListeners();
  }

  @override
  void cancel() {}

  @override
  void demand(SearchDemand demand) {
    final wanted = ranges.wantedBy(demand);
    final missing = wanted == null ? null : ranges.missing(wanted);
    if (missing == null) return;
    _hold(missing);
    notifyListeners();
  }

  @override
  skir.DataValue rowOf(skir.ResourceId candidate) =>
      skir.DataValue.wrapStringValue(candidate.value);
}
