import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Not, or, and brackets in the query field, as a person types them.
void main() {
  for (final (keys, shown, expected) in [
    ("NOT kind:page ", "NOT * ", "not page"),
    ("not kind:page ", "not * ", "not page"),
    ("!kind:page ", "!* ", "not page"),
    ("-kind:page ", "-* ", "not page"),
    ("lamp !kind:page road", "lamp !* road", "not page 'lamp road'"),
    ("kind:page NOT tag:World ", "* NOT * ", "(page and not World)"),
    ("tag:World | tag:Harbour ", "* | * ", "(World or Harbour)"),
    ("tag:World or tag:Harbour ", "* or * ", "(World or Harbour)"),
    ("tag:World & lamp", "* & lamp", "World 'lamp'"),
    (
      "!(kind:page | tag:World ) & lamp",
      "!(* | * ) & lamp",
      "not (page or World) 'lamp'",
    ),
    (
      "tag:Harbour AND (kind:page OR NOT tag:World )",
      "* AND (* OR NOT * )",
      "(Harbour and (page or not World))",
    ),
    (
      "!(kind:page|tag:World)&lamp",
      "!(*|*)&lamp",
      "not (page or World) 'lamp'",
    ),
    ("do not enter", "do not enter", "'do not enter'"),
  ]) {
    testWidgets("typed key by key: $keys", (tester) async {
      final (:panel, :source) = await tester._open();
      await panel.queryBar.press(keys);
      await panel.settle();
      expect(panel.queryBar.shown, shown);
      expect(_asked(source), expected);
    });
  }

  testWidgets("an operator on its way is never searched for", (tester) async {
    final (:panel, :source) = await tester._open();
    final seen = <String>{};
    for (final key in "lamp !(kind:page | tag:World ) ".characters) {
      await panel.queryBar.press(key);
      await tester.pump(_answered);
      seen.add(_asked(source));
    }
    expect(seen, {
      "'l'",
      "'la'",
      "'lam'",
      "'lamp'",
      "not (page or World) 'lamp'",
    });
  });

  testWidgets("the field says what is missing and the results stay", (
    tester,
  ) async {
    final (:panel, :source) = await tester._open();
    await panel.queryBar.press("lamp");
    await panel.search.show(source, [resultNode("alpha")]);
    await panel.queryBar.press(" !");
    await panel.settle();
    expect(panel.shows("a filter to leave out"), isTrue);
    await panel.queryBar.press("(kind:page ");
    await panel.settle();
    expect(panel.shows(") to close the group"), isTrue);
    expect(panel.search.result("Result alpha").isShown, isTrue);
  });

  testWidgets("a filter from the suggestions goes behind the operator", (
    tester,
  ) async {
    final (:panel, :source) = await tester._open();
    await panel.queryBar.press("lamp NOT ");
    await panel.tapOn(find.text("Tag").last);
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.queryBar.shown, "lamp NOT * ");
    expect(panel.queryBar.leftOut, ["Tag: Harbour"]);
    await panel.queryBar.press("| k");
    await panel.press(LogicalKeyboardKey.tab);
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.queryBar.shown, "lamp NOT * | * ");
    expect(_asked(source), "(not Harbour or page) 'lamp'");
  });

  testWidgets("a value stays the first choice while a longer one is possible", (
    tester,
  ) async {
    final (:panel, :source) = await tester._open();
    await panel.queryBar.press("not place:Harbour ");
    await panel.settle();
    await panel.press(LogicalKeyboardKey.enter);
    await panel.settle();
    expect(panel.queryBar.filters, ["Place: Harbour"]);
    expect(_asked(source), "not Harbour");
  });

  testWidgets("the arrow keys go before, between and behind the filters", (
    tester,
  ) async {
    final (:panel, :source) = await tester._open();
    await panel.queryBar.type("tag:World tag:Harbour");
    await panel.press(LogicalKeyboardKey.arrowLeft);
    await panel.queryBar.press("| ");
    expect(_asked(source), "(World or Harbour)");
    await panel._walk(LogicalKeyboardKey.arrowLeft, 4);
    await panel.queryBar.press("!(");
    await panel._walk(LogicalKeyboardKey.arrowRight, 5);
    await panel.queryBar.press(") lamp");
    await panel.settle();
    expect(panel.queryBar.shown, "!(* | *) lamp");
    expect(_asked(source), "not (World or Harbour) 'lamp'");

    await panel._walk(LogicalKeyboardKey.arrowLeft, 6);
    await panel.press(LogicalKeyboardKey.backspace);
    expect(panel.queryBar.filters, ["Tag: World"]);
    expect(panel.queryBar.shown, "!(* | ) lamp");
  });

  testWidgets("a click on a filter leaves out what it finds, and back", (
    tester,
  ) async {
    final (:panel, :source) = await tester._open();
    await panel.queryBar.type("lamp kind:page");
    await panel.settle();
    await panel.queryBar.turnFilter("Kind: page");
    expect(panel.queryBar.shown, "lamp not *");
    expect(_asked(source), "not page 'lamp'");
    expect(panel.queryBar.isFocused, isTrue);
    await panel.queryBar.turnFilter("Kind: page");
    expect(panel.queryBar.shown, "lamp *");
    expect(_asked(source), "page 'lamp'");
  });

  testWidgets("the query is copied and cut as text that gives it again", (
    tester,
  ) async {
    final (:panel, :source) = await tester._open();
    final clipboard = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == "Clipboard.setData") {
          clipboard.add((call.arguments as Map)["text"] as String);
        }
        return null;
      },
    );
    const query = "!(kind:page | tag:World) & lamp";
    await panel.queryBar.type(query);
    await panel.settle();
    final before = _asked(source);
    await panel.pressPrimary(LogicalKeyboardKey.keyA);
    await panel.pressPrimary(LogicalKeyboardKey.keyC);
    expect(clipboard, [query]);
    await panel.pressPrimary(LogicalKeyboardKey.keyX);
    await panel.settle();
    expect(clipboard, [query, query]);
    expect(panel.queryBar.shown, "");
    await panel.queryBar.type(clipboard.last);
    await panel.settle();
    expect(panel.queryBar.filters, ["Kind: page", "Tag: World"]);
    expect(_asked(source), before);
  });
}

/// Longer than a search waits for further typing.
const _answered = Duration(milliseconds: 200);

/// What [source] was asked for last: the filters, then the words.
String _asked(FakeSearchSource source) {
  final SearchQueryContext(:selectorExpression, :normalizedQuery) =
      source.lastSearchContext;
  return [
    if (selectorExpression != null) _written(selectorExpression),
    if (normalizedQuery.isNotEmpty) "'$normalizedQuery'",
  ].join(" ");
}

String _written(SearchSelectorExpression expression) => switch (expression) {
  SearchSelectorLeafExpression(:final selector) => selector.value!,
  SearchSelectorNotExpression(:final expression) =>
    "not ${_written(expression)}",
  SearchSelectorBinaryExpression(:final operator, :final left, :final right) =>
    "(${_written(left)} ${operator.name} ${_written(right)})",
};

extension on PanelDriver {
  Future<void> _walk(LogicalKeyboardKey key, int steps) async {
    for (var step = 0; step < steps; step++) {
      await press(key);
    }
  }
}

extension on WidgetTester {
  Future<({PanelDriver panel, FakeSearchSource source})> _open() async {
    final source = FakeSearchSource(
      selectors: const [
        KeyValueSelectorDefinition(
          id: "kind",
          key: "kind:",
          multiplicity: QueryMultiplicity.single,
          value: QuerySelectorValue.enumValue(["page", "book"]),
        ),
        KeyValueSelectorDefinition(
          id: "tag",
          key: "tag:",
          value: QuerySelectorValue.enumValue(["Harbour", "World"]),
        ),
        KeyValueSelectorDefinition(
          id: "place",
          key: "place:",
          value: QuerySelectorValue.enumValue(["Harbour wall", "Harbour"]),
        ),
      ],
    );
    final (panel, _) = await openFromButton<void>(
      (context) => showPalette(
        context,
        PaletteRequest(
          contributionBuilder: (_) =>
              SearchContribution(session: searchSession(source)),
          rowRenderers: searchRows(density: SearchResultDensity.row),
        ),
      ),
    );
    return (panel: panel, source: source);
  }
}
