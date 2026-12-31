import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a result without a renderer names the missing renderer", (
    tester,
  ) async {
    final (:panel, :source, outcome: _) = await tester._openPalette(rows: {});

    await panel.search.show(source, [resultNode("alpha")]);

    expect(panel.shows("alpha"), isTrue);
    expect(panel.shows("Missing renderer test-row"), isTrue);
  });

  testWidgets("Space toggles the selection of the focused result", (
    tester,
  ) async {
    final (:panel, :source, outcome: _) = await tester._openPalette();
    await panel.search.show(source, [resultNode("alpha"), resultNode("beta")]);
    final alpha = panel.search.result("Result alpha");
    final beta = panel.search.result("Result beta");

    // The focused result also reads as selected, because Enter would open it.
    // So the focus moves away before each look.
    await beta.focus();
    await panel.press(LogicalKeyboardKey.space);
    await alpha.focus();
    expect(beta.isSelected, isTrue);

    await beta.focus();
    await panel.press(LogicalKeyboardKey.space);
    await alpha.focus();
    expect(beta.isSelected, isFalse);
  });

  for (final number in [1, 3, 9]) {
    testWidgets("the shortcut with digit $number opens result $number", (
      tester,
    ) async {
      final activated = <String>[];
      final (:panel, :source, outcome: _) = await tester._openPalette(
        activated: activated,
      );
      await panel.search.show(source, [
        for (var i = 1; i <= 10; i++) resultNode("item$i"),
      ]);

      await panel.search.activateByShortcut(number);

      expect(activated, ["item$number"]);
    });
  }

  testWidgets("the first load says so, and stale results stay", (tester) async {
    final (:panel, :source, outcome: _) = await tester._openPalette();
    source.emitSnapshot(SearchSourceSnapshot.loading());
    await panel.settle();
    expect(panel.shows(searchLoadingSemanticLabel), isTrue);

    source.emitSnapshot(
      SearchSourceSnapshot.loading(
        nodes: [
          SearchNode.result(
            result: searchResult("alpha").copyWith(isStale: true),
          ),
        ],
      ),
    );
    await panel.settle();
    expect(panel.shows(searchLoadingSemanticLabel), isFalse);
    expect(panel.search.result("Result alpha").isShown, isTrue);
  });

  testWidgets("the arrow keys mark a result while the query keeps the "
      "keyboard, and bring it into view", (tester) async {
    final activated = <String>[];
    final (:panel, :source, outcome: _) = await tester._openPalette(
      activated: activated,
    );
    await panel.search.show(source, [
      sectionNode("Items", [
        for (var i = 1; i <= 40; i++) resultNode("item$i"),
      ]),
    ]);

    for (var step = 0; step < 30; step++) {
      await panel.press(LogicalKeyboardKey.arrowDown);
    }
    expect(panel.queryBar.isFocused, isTrue);
    expect(panel.search.result("Result item31").isShown, isTrue);
    await panel.press(LogicalKeyboardKey.enter);
    expect(activated, ["item31"]);

    await panel.queryBar.type("i");
    await panel.settle();
    await panel.press(LogicalKeyboardKey.enter);
    expect(activated.last, "item1", reason: "another query starts at the top");
  });

  testWidgets("the query and the shortcuts stay in place when the results "
      "change", (tester) async {
    final (:panel, :source, outcome: _) = await tester._openPalette();
    await panel.search.show(source, [
      for (var i = 0; i < 10; i++) resultNode("item$i"),
    ]);
    Set<Offset> places() => {
      panel.queryBar.rect.topLeft,
      tester.getRect(find.byType(ActionRow)).bottomLeft,
    };
    final before = places();

    await panel.search.show(source, [resultNode("item1")]);

    expect(places(), before);
  });

  testWidgets("a palette opened from a page takes the place of the shortcuts "
      "below that page", (tester) async {
    final source = FakeSearchSource();
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Column(
          children: [
            Expanded(
              child: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (context) => Button(
                    label: "Open",
                    onPressed: () => showPalette<void>(
                      context,
                      PaletteRequest(
                        contributionBuilder: (_) =>
                            SearchContribution(session: searchSession(source)),
                        rowRenderers: searchRows(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const ActionRow(),
          ],
        ),
      ),
    );

    await panel.tapOn(find.text("Open"));

    final rows = tester.renderObjectList<RenderBox>(find.byType(ActionRow));
    final bottoms = [
      for (final row in rows)
        row.localToGlobal(row.size.bottomLeft(Offset.zero)),
    ];
    expect(bottoms, hasLength(2));
    expect(bottoms.toSet(), hasLength(1), reason: "one bar covers the other");
  });

  testWidgets("the last results stay until the next query is answered, and "
      "leave when that takes long", (tester) async {
    final (:panel, :source, outcome: _) = await tester._openPalette();
    await panel.search.show(source, [resultNode("alpha"), resultNode("beta")]);

    source.firstAnswer = SearchSourceSnapshot.loading(
      nodes: [resultNode("gamma")],
    );
    await tester.enterText(
      find.descendant(
        of: find.byType(PaletteQueryBar),
        matching: find.byType(EditableText),
      ),
      "a",
    );
    await tester.pump(_answered);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text("Result alpha"), findsOne);
    expect(find.text("Result gamma"), findsNothing);

    await tester.pump(const Duration(milliseconds: 400));
    await panel.settle();
    expect(find.text("Result alpha"), findsNothing);
    expect(find.text("Result gamma"), findsOne);

    await panel.search.show(source, [resultNode("beta")]);
    expect(find.text("Result beta"), findsOne);
  });

  group("filters", () {
    const kind = KeyValueSelectorDefinition(
      id: "kind",
      key: "kind:",
      multiplicity: QueryMultiplicity.single,
      description: "What you want to find",
      value: QuerySelectorValue.enumValue(["page", "book"]),
    );
    const owner = KeyValueSelectorDefinition(
      id: "owner",
      key: "in:",
      multiplicity: QueryMultiplicity.single,
      value: QuerySelectorValue.sourceBacked(),
    );
    final many = [
      kind,
      owner,
      for (var i = 1; i <= 10; i++)
        KeyValueSelectorDefinition(id: "more$i", key: "more$i:"),
    ];

    testWidgets("are picked by click, then their value, and combine with the "
        "words before them", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        selectors: const [kind],
      );
      await panel.queryBar.type("the");
      await panel.tapOn(find.text("Kind"));
      expect(panel.queryBar.text, "the kind:");
      expect(panel.shows("page"), isTrue);

      await panel.press(LogicalKeyboardKey.arrowDown);
      await panel.press(LogicalKeyboardKey.enter);

      expect(panel.queryBar.filters, ["Kind: book"]);
      expect(panel.queryBar.shown, "the * ");
      expect(panel.queryBar.isFocused, isTrue);
      source.expectLastSearchContext(
        normalizedQuery: "the",
        selectors: const [
          SearchParsedSelector(selectorId: "kind", key: "kind:", value: "book"),
        ],
      );
    });

    testWidgets("are completed with Tab from their first letter, and so are "
        "their values", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        selectors: const [kind],
        commands: [
          for (final label in ["Open", "Rename"])
            SearchCommand.single<String>(
              id: SearchCommandId(label),
              presentation: SearchCommandPresentation(label: label),
              matcher: const SearchResultMatcher(testResultType),
              execute: (_, _, _) async => const SearchCommandResult.cancelled(),
            ),
        ],
      );
      await panel.search.show(source, [resultNode("alpha")]);
      await panel.queryBar.type("the k");
      expect(find.text("ind:"), findsOne);

      await panel.press(LogicalKeyboardKey.tab);
      await panel.queryBar.press("b");
      await panel.press(LogicalKeyboardKey.tab);

      expect(panel.queryBar.filters, ["Kind: book"]);
      expect(panel.queryBar.shown, "the * ");
      expect(panel.queryBar.isFocused, isTrue);
    });

    testWidgets("are completed with a click on the key behind their name", (
      tester,
    ) async {
      final (:panel, source: _, outcome: _) = await tester._openPalette(
        selectors: const [kind],
      );
      await panel.queryBar.type("the k");

      await tester.tap(
        find.descendant(
          of: find.byType(PaletteCompletionHint),
          matching: find.byType(CommandKeysDisplay),
        ),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(panel.queryBar.isFocused, isTrue);

      await panel.queryBar.press("book ");
      await panel.settle();
      expect(panel.queryBar.filters, ["Kind: book"]);
      expect(panel.queryBar.shown, "the * ");
    });

    testWidgets("that are typed out become the same filters", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        selectors: const [kind],
      );
      await panel.queryBar.press("the kind:book");
      expect(panel.queryBar.filters, isEmpty);
      await panel.queryBar.press(" ");
      await panel.settle();

      expect(panel.queryBar.filters, ["Kind: book"]);
      expect(source.lastSearchContext.normalizedQuery, "the");
    });

    testWidgets("are taken out with a click, and with Backspace right behind "
        "them", (tester) async {
      final (:panel, source: _, outcome: _) = await tester._openPalette(
        selectors: const [kind, owner],
      );
      await panel.queryBar.type("the kind:page in:Atlas");
      await panel.settle();
      expect(panel.queryBar.filters, ["Kind: page", "In: Atlas"]);

      await panel.press(LogicalKeyboardKey.backspace);
      expect(panel.queryBar.filters, ["Kind: page"]);

      await panel.queryBar.removeFilter("Kind: page");
      expect(panel.queryBar.filters, isEmpty);
      expect(panel.queryBar.isFocused, isTrue);
    });

    testWidgets("keep their value until another one is chosen", (tester) async {
      final (:panel, source: _, outcome: _) = await tester._openPalette(
        selectors: const [kind],
      );
      await panel.queryBar.type("kind:page the");
      await panel.settle();
      final place = tester.getRect(find.text("Kind").last);
      await panel.tapOn(find.text("Kind").last);
      expect(panel.queryBar.filters, ["Kind: page"]);
      await panel.press(LogicalKeyboardKey.escape);
      expect(panel.queryBar.filters, ["Kind: page"]);
      expect(tester.getRect(find.text("Kind").last), place);

      await panel.tapOn(find.text("Kind").last);
      await panel.queryBar.press("book");
      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.queryBar.filters, ["Kind: book"]);
    });

    testWidgets("uncover results that are in their place already", (
      tester,
    ) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        selectors: const [kind],
      );
      await panel.search.show(source, [
        for (var i = 1; i <= 5; i++) resultNode("item$i"),
      ]);
      await panel.queryBar.type("kind:");
      await panel.search.show(source, [resultNode("item5")]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      final row = panel.search.result("Result item5");
      final place = row.rect;
      await panel.settle();

      expect(row.rect, place);
    });

    testWidgets("can be left behind when they find nothing", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        selectors: const [kind],
      );
      await panel.queryBar.type("kind:page the");
      await panel.search.show(source, []);
      await panel.tapOn(find.widgetWithText(Button, "Search everywhere").first);
      expect(panel.queryBar.filters, isEmpty);
      expect(source.lastSearchContext.normalizedQuery, "the");
    });

    testWidgets("ask the source for values it knows, which say what they are, "
        "and say when that fails", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        selectors: const [kind, owner],
      );
      source.completionResult = const SearchSelectorCompletionResult(
        values: [
          SearchFilterValue("Coastal Tales", kind: "Book", detail: "12 pages"),
          SearchFilterValue("Atlas"),
        ],
      );
      await panel.queryBar.type("kind:page in:");
      expect(panel.shows("Finding values…"), isTrue);
      await tester.pump(_answered);
      await panel.settle();
      expect(source.completionRequests.single.selectorId, "owner");
      expect(source.completionRequests.single.scope, isNotNull);
      expect(panel.shows("Book"), isTrue);
      expect(panel.shows("12 pages"), isTrue);
      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.queryBar.filters, ["Kind: page", "In: Coastal Tales"]);

      source.completionError = StateError("offline");
      await panel.queryBar.press("in:other");
      await tester.pump(_answered);
      await panel.settle();
      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.queryBar.filters, ["Kind: page", "In: other"]);
    });

    testWidgets("that do not fit are found through More with the keyboard, "
        "and Escape returns to the query", (tester) async {
      final (:panel, source: _, outcome: _) = await tester._openPalette(
        selectors: many,
      );
      await panel.queryBar.type("village");
      await panel.tabTo("More", limit: 30);
      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.queryBar.text, "");
      await panel.queryBar.type("more10");
      await panel.settle();
      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.queryBar.text, "village more10:");

      await panel.press(LogicalKeyboardKey.escape);
      expect(panel.queryBar.text, "village ");
      await panel.tapOn(find.text("More"));
      await panel.press(LogicalKeyboardKey.escape);
      expect(panel.queryBar.text, "village ");
      expect(panel.queryBar.isFocused, isTrue);
    });

    for (final width in [1136.0, 800.0, 390.0, 340.0]) {
      for (final textScale in [1.0, 2.0, 3.0]) {
        testWidgets("keep one line with More in reach at $width wide and "
            "$textScale text", (tester) async {
          var more = 0;
          await tester._showFilters(
            many,
            width: width,
            textScale: textScale,
            onMore: () => more++,
          );

          final places = tester._filterPlaces;
          expect({for (final place in places) place.center.dy}, hasLength(1));
          expect(places.length, lessThanOrEqualTo(9));
          expect(places.last.right, lessThanOrEqualTo(width));
          await tester.tap(find.text("More"));
          expect(more, 1);
        });
      }
    }

    testWidgets("Tab goes round the results, the buttons, the filters and the "
        "query when no result has actions", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        selectors: const [kind, owner],
        activated: [],
      );
      await panel.search.show(source, [resultNode("alpha")]);

      await panel.press(LogicalKeyboardKey.tab);
      expect(panel.search.result("Result alpha").isFocused, isTrue);
      for (final control in ["Close", "Kind", "In"]) {
        await panel.press(LogicalKeyboardKey.tab);
        expect(panel.hasFocusOn(control), isTrue, reason: control);
      }
      await panel.press(LogicalKeyboardKey.tab);
      expect(panel.queryBar.isFocused, isTrue);

      for (final control in ["In", "Kind", "Close"]) {
        await panel.pressShifted(LogicalKeyboardKey.tab);
        expect(panel.hasFocusOn(control), isTrue, reason: control);
      }
    });

    testWidgets("Tab goes round the list behind More too", (tester) async {
      final (:panel, source: _, outcome: _) = await tester._openPalette(
        selectors: many,
      );
      await panel.tapOn(find.text("More"));
      for (var round = 0; round < 2; round++) {
        await panel.tabTo("More2", limit: 20);
        for (var tabs = 0; tabs < 20 && !panel.queryBar.isFocused; tabs++) {
          await panel.press(LogicalKeyboardKey.tab);
        }
        expect(panel.queryBar.isFocused, isTrue);
      }
    });

    testWidgets("leave out More when all of them fit", (tester) async {
      await tester._showFilters(many.take(4).toList(), width: 1136);
      expect(tester._filterPlaces, hasLength(4));
      expect(find.text("More"), findsNothing);
    });
  });

  group("a result with more than one command", () {
    late List<String> ran;
    late List<SearchCommand> commands;
    setUp(() {
      ran = [];
      SearchCommand command(String label) => SearchCommand.single<String>(
        id: SearchCommandId(label),
        presentation: SearchCommandPresentation(label: label),
        matcher: const SearchResultMatcher(testResultType),
        execute: (_, value, _) async {
          ran.add("$label $value");
          return const SearchCommandResult.completed(
            surfaceEffect: SearchSurfaceEffect.refresh(),
          );
        },
      );
      commands = [command("Open"), command("Rename")];
    });

    testWidgets("offers the others with Tab", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        commands: commands,
      );
      await panel.search.show(source, [
        resultNode("alpha"),
        resultNode("beta"),
      ]);
      await panel.press(LogicalKeyboardKey.arrowDown);
      await panel.press(LogicalKeyboardKey.tab);
      expect(panel.shows("Open"), isTrue);
      await panel.press(LogicalKeyboardKey.arrowDown);
      await panel.press(LogicalKeyboardKey.enter);
      expect(ran.single, startsWith("Rename"));
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets("shows them on the row under the pointer, which reacts as a "
        "whole", (tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        commands: commands,
      );
      await panel.search.show(source, [
        resultNode("alpha"),
        resultNode("beta"),
      ]);
      Finder rename() => find.widgetWithText(Button, "Rename");
      expect(rename(), findsOne, reason: "of the marked row");

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(panel.search.result("Result beta").rect.center);
      await panel.settle();
      expect(rename(), findsNWidgets(2));

      await mouse.moveTo(tester.getCenter(find.byTooltip("More actions").last));
      await panel.settle();
      expect(rename(), findsNWidgets(2));
      await tester.tap(rename().last, kind: PointerDeviceKind.mouse);
      await panel.settle();
      expect(ran.single, "Rename ${searchResult("beta").payload}");
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group("a command that asks for more", () {
    late FakeSearchSource asked;
    late List<String?> answers;
    late SearchCommand ask;
    setUp(() {
      asked = FakeSearchSource(
        initialSnapshot: readySnapshot(nodes: [resultNode("target")]),
      );
      answers = [];
      ask = searchCommand(
        execute: (context, _, _) async {
          final answer = await context.prompts.show<String>(
            (context) => showPalette(context, _question(asked)),
          );
          answers.add(answer);
          return answer == null
              ? const SearchCommandResult.cancelled()
              : const SearchCommandResult.completed();
        },
      );
    });

    Future<PanelDriver> openQuestion(WidgetTester tester) async {
      final (:panel, :source, outcome: _) = await tester._openPalette(
        commands: [ask],
      );
      await panel.queryBar.type("find");
      await panel.search.show(source, [
        resultNode("alpha"),
        resultNode("beta"),
      ]);
      await panel.press(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await panel.settle();
      expect(panel.search.result("Result target").isShown, isTrue);
      expect(panel.search.result("Result alpha").isShown, isFalse);
      expect(panel.queryBar.text, "");
      return panel;
    }

    testWidgets("gets its answer in the same palette", (tester) async {
      final panel = await openQuestion(tester);
      await panel.press(LogicalKeyboardKey.enter);
      expect(answers, ["target"]);
      expect(asked.disposeCount, 1);
      expect(find.byType(PaletteContent), findsNothing);
    });

    testWidgets("goes back to its query and row with Escape", (tester) async {
      final panel = await openQuestion(tester);
      await panel.queryBar.type("other");
      await panel.press(LogicalKeyboardKey.escape);

      expect(answers, [null]);
      expect(panel.queryBar.text, "find");
      expect(panel.queryBar.isFocused, isTrue);
      expect(panel.search.result("Result beta").isSelected, isTrue);
    });

    testWidgets("ends with the whole palette from its close button", (
      tester,
    ) async {
      final panel = await openQuestion(tester);
      await panel.tapOn(find.byTooltip("Close"));
      expect(answers, [null]);
      expect(find.byType(PaletteContent), findsNothing);
    });
  });

  testWidgets("a question ends without an answer when it is cancelled", (
    tester,
  ) async {
    final cancelled = Completer<void>();
    final (:panel, source: _, :outcome) = await tester._openPalette(
      cancelled: cancelled.future,
    );
    expect(outcome.completed, isFalse);

    cancelled.complete();
    await panel.settle();

    expect(outcome.completed, isTrue);
    expect(find.byType(PaletteContent), findsNothing);
  });

  testWidgets("effects of a command still run after it closed the palette", (
    tester,
  ) async {
    final opened = <String>[];
    final source = FakeSearchSource(
      initialSnapshot: readySnapshot(nodes: [resultNode("alpha")]),
    );
    final value = Provider((ref) => "alpha");
    final (panel, _) = await tester.openFromButton<void>(
      (context) => showPalette(
        context,
        PaletteRequest(
          contributionBuilder: (ref) => SearchContribution(
            session: searchSession(
              source,
              commands: [
                searchCommand(
                  execute: (_, _, _) async =>
                      const SearchCommandResult.completed(
                        hostEffects: [NamedHostEffect("open")],
                      ),
                ),
              ],
            ),
            hostEffectExecutors: [
              SearchHostEffectExecutor<NamedHostEffect>((_) async {
                await Future<void>.delayed(const Duration(seconds: 1));
                opened.add(ref.read(value));
              }),
            ],
          ),
          rowRenderers: searchRows(),
        ),
      ),
    );
    await panel.press(LogicalKeyboardKey.enter);
    expect(find.byType(PaletteContent), findsNothing);
    await tester.pump(const Duration(seconds: 2));

    expect(opened, ["alpha"]);
    expect(source.disposeCount, 1);
  });
}

/// Longer than a filter waits for further typing.
const _answered = Duration(milliseconds: 200);

/// A search over [source] that ends with the ID of the chosen result.
PaletteRequest<String> _question(FakeSearchSource source) => PaletteRequest(
  contributionBuilder: (_) => SearchContribution(
    session: SearchSession(
      source: source,
      interaction: SearchInteraction(
        activation: SearchActivation.custom(
          dependencies: const [],
          evaluate: (_, _) => const SearchActivationState.enabled(),
          activate: (_, result) async =>
              SearchActivationResult.complete(result.id),
        ),
        selectionMode: SearchSelectionMode.single,
      ),
    ),
  ),
  rowRenderers: searchRows(),
);

extension on WidgetTester {
  /// Opens the palette in a window of its own over a source the test drives.
  Future<
    ({PanelDriver panel, FakeSearchSource source, FlowOutcome<void> outcome})
  >
  _openPalette({
    List<QuerySelectorDefinition> selectors = const [],
    List<SearchCommand> commands = const [],
    List<String>? activated,
    Map<String, SearchResultRowBuilder>? rows,
    Future<void>? cancelled,
  }) async {
    final source = FakeSearchSource(selectors: selectors);
    final (panel, outcome) = await openFromButton<void>(
      (context) => showPalette(
        context,
        PaletteRequest(
          contributionBuilder: (_) => SearchContribution(
            session: searchSession(
              source,
              commands: commands,
              activated: activated,
              selectionMode: commands.isEmpty && activated == null
                  ? SearchSelectionMode.multiple
                  : SearchSelectionMode.single,
            ),
          ),
          rowRenderers: rows ?? searchRows(density: SearchResultDensity.row),
        ),
        cancelled: cancelled,
      ),
    );
    return (panel: panel, source: source, outcome: outcome);
  }

  Future<void> _showFilters(
    List<KeyValueSelectorDefinition> filters, {
    required double width,
    double textScale = 1,
    VoidCallback? onMore,
  }) => pumpPanel(
    [window(Size(width, 900))],
    at: PanelLocation.component(
      Align(
        alignment: Alignment.topLeft,
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: PaletteFilters(
              filters: filters,
              onFilter: (_) {},
              onMore: onMore ?? () {},
            ),
          ),
        ),
      ),
    ),
  );

  List<Rect> get _filterPlaces => [
    for (final button in find.byType(Pressable).evaluate())
      getRect(find.byWidget(button.widget)),
  ];
}
