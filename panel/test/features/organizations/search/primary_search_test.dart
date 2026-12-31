import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a query typed again shows what the Realm finds now, never what "
      "it found before", (tester) async {
    final dragon = tag("Red Dragon");
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(tags: [dragon, tag("Green Goblin")]),
    ]);
    final saved = panel.world.requireRealm;
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.queryBar.type("dragon");
    await tester.pump(_answered);
    await panel.settle();
    expect(panel.search.result("Red Dragon").isShown, isTrue);
    await panel.queryBar.type("goblin");
    await tester.pump(_answered);
    await panel.settle();
    expect(panel.search.result("Green Goblin").isShown, isTrue);

    // The Realm takes a while from here, so a row shown at once is a kept one.
    saved
      ..remoteChange((edit) => edit.delete(dragon.tagId))
      ..latency = const Duration(seconds: 1);
    await panel.queryBar.type("dragon");
    expect(panel.search.result("Red Dragon").isShown, isFalse);
    await tester.pump(const Duration(milliseconds: 500));
    expect(panel.search.result("Red Dragon").isShown, isFalse);
    await tester.pump(const Duration(seconds: 2));
    await panel.settle();
    expect(panel.search.result("Red Dragon").isShown, isFalse);
    expect(saved.collectionReads.last.search, "dragon");
  });

  testWidgets("typing quickly asks the Realm for the last query only", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(tags: [tag("Red Dragon")]),
    ]);
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    for (final query in ["d", "dr", "dra", "drag"]) {
      await panel.queryBar.type(query);
    }
    await tester.pump(_answered);
    await panel.settle();

    expect(
      panel.world.requireRealm.collectionReads.map((read) => read.search),
      ["", "drag"],
    );
  });

  testWidgets("scrolling goes on past the first range, and back to the top", (
    tester,
  ) async {
    await _inMonsterSearch(tester, (panel) async {
      expect(panel.monsterRanges, [0]);

      await panel.scrollResultsTo("Monster 329", by: -400);
      expect(panel.monsterRanges, [
        0,
        100,
        200,
      ], reason: "each range is read once, when the list comes near it");

      await panel.scrollResultsTo("Monster 100", by: 400);
      expect(panel.search.result("Monster 101").isShown, isTrue);
    });
  }, timeout: _scrollTimeout);

  testWidgets("the arrow keys walk past the first range", (tester) async {
    await _inMonsterSearch(tester, (panel) async {
      await panel.scrollResultsTo("Monster 190", by: -400);
      await panel.search.result("Monster 190").focus();

      for (var number = 191; number <= 205; number++) {
        await panel.press(LogicalKeyboardKey.arrowDown);
        expect(panel.search.result("Monster $number").isFocused, isTrue);
      }
    });
  }, timeout: _scrollTimeout);

  testWidgets("the keyboard focus follows its result to a place that was not "
      "loaded once the new order is asked for", (tester) async {
    await _inMonsterSearch(tester, (panel) async {
      await panel.search.result("Monster 101").focus();
      final saved = panel.world.requireRealm;
      final first = saved.document.entries.values.firstWhere(
        (entry) =>
            saved.document.catalog.appearanceOf(entry.content).label ==
            "Monster 101",
      );
      saved.remoteChange(
        (edit) => edit.set(
          authoredFieldLocation(first.id, ["name"]),
          skir.DataValue.wrapStringValue("Monster 999"),
        ),
      );
      await panel.settle();
      expect(panel.search.result("Monster 999").isFocused, isTrue);

      await panel.pressShifted(LogicalKeyboardKey.enter);

      expect(panel.search.result("Monster 999").isFocused, isTrue);
      expect(panel.search.result("Monster 329").isShown, isTrue);
      expect(panel.search.result("Monster 100").isShown, isFalse);
    });
  }, timeout: _scrollTimeout);

  group("the resources as a full list", () {
    testWidgets("keep their place, focus and selection on the way in and "
        "back, and read nothing again", (tester) async {
      await _inMonsterSearch(tester, (panel) async {
        await panel.scrollResultsTo("Monster 140", by: -400);
        final row = panel.search.result("Monster 140");
        await row.focus();
        await panel.press(LogicalKeyboardKey.space);
        final place = row.rect;
        final reads = panel.monsterRanges;

        await panel.tapOn(find.byTooltip(_showResources));
        expect(row.rect, place);
        expect((row.isFocused, row.isSelected), (true, true));

        await panel.scrollResultsTo("Monster 150", by: -200);
        await panel.tapOn(find.byTooltip(_showAll));
        expect(row.rect, place);
        expect((row.isFocused, row.isSelected), (true, true));
        expect(panel.monsterRanges, reads);
        expect(find.byTooltip(_showResources), findsOneWidget);
      });
    }, timeout: _scrollTimeout);

    testWidgets("are opened and left with the keyboard, and show no other "
        "group", (tester) async {
      await _inAcmeSearch(tester, (panel) async {
        expect(panel.shows("Organizations"), isTrue);

        await panel.tabTo(_showResources);
        await panel.press(LogicalKeyboardKey.enter);
        expect(panel.shows("Organizations"), isFalse);
        expect(panel.hasFocusOn(_showAll), isTrue);

        await panel.press(LogicalKeyboardKey.arrowDown);
        expect(panel.search.result("Acme 1").isFocused, isTrue);

        await panel.press(LogicalKeyboardKey.escape);
        await panel.tabTo(_showAll);
        await panel.press(LogicalKeyboardKey.enter);
        expect(panel.shows("Organizations"), isTrue);
        expect(panel.hasFocusOn(_showResources), isTrue);
      });
    });

    testWidgets("stay open for another query, also when it finds none of "
        "them", (tester) async {
      await _inAcmeSearch(tester, (panel) async {
        await panel.tapOn(find.byTooltip(_showResources));

        await panel.queryBar.type("qqq");
        await tester.pump(_answered);
        await panel.settle();
        expect(panel.shows("Resources"), isTrue);
        expect(panel.shows("Organizations"), isFalse);

        await panel.queryBar.type("acme 2");
        await tester.pump(_answered);
        await panel.settle();
        expect(panel.search.result("Acme 2").isShown, isTrue);
        expect(panel.search.result("Acme 1").isShown, isFalse);
      });
    });
  });

  group("a new order made by someone else", () {
    testWidgets("waits with a notice, and leaves the focus and selection on "
        "their result", (tester) async {
      await _inReorderedSearch(tester, (panel) async {
        expect(panel.topDown(["999", "101", "102"]), isTrue);
        expect(panel.shows(_orderNotice), isTrue);
        final row = panel.search.result("Monster 101");
        expect((row.isFocused, row.isSelected), (true, true));

        await panel.pressShifted(LogicalKeyboardKey.enter);

        expect(panel.topDown(["101", "102", "999"]), isTrue);
        expect(panel.shows(_orderNotice), isFalse);
        expect((row.isFocused, row.isSelected), (true, true));
      });
    });

    testWidgets("is reached with Tab, and hands the focus back", (
      tester,
    ) async {
      await _inReorderedSearch(tester, (panel) async {
        await panel.tabTo("Show new order", limit: 30);
        await panel.press(LogicalKeyboardKey.enter);

        expect(panel.topDown(["101", "102", "999"]), isTrue);
        expect(
          panel.search.result("Monster 102").isFocused,
          isTrue,
          reason: "Tab went over this result on its way to the button",
        );
      });
    });

    testWidgets("hands the focus back as well when the shortcut is pressed on "
        "its button", (tester) async {
      await _inReorderedSearch(tester, (panel) async {
        await panel.tabTo("Show new order", limit: 30);
        await panel.pressShifted(LogicalKeyboardKey.enter);

        expect(panel.topDown(["101", "102", "999"]), isTrue);
        expect(
          panel.search.result("Monster 102").isFocused,
          isTrue,
          reason: "Tab went over this result on its way to the button",
        );
      });
    });
  });

  testWidgets("opened from a page, a result leaves out that page", (
    tester,
  ) async {
    final arrival = ExampleRealm.named
        .firstWhere((it) => it.$1.endsWith(": Arrival at the quay"))
        .$2;
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]);

    final pageInPalette = find.descendant(
      of: find.byType(PaletteContent),
      matching: find.text("Arrival at the quay"),
    );
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.queryBar.type("welcome");
    await tester.pump(_answered);
    await panel.settle();
    expect(panel.search.result("Welcome").isShown, isTrue);
    expect(pageInPalette, findsOneWidget);

    await panel.press(LogicalKeyboardKey.escape);
    await panel.openSurface(arrival);
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.queryBar.type("welcome");
    await tester.pump(_answered);
    await panel.settle();
    expect(panel.search.result("Welcome").isShown, isTrue);
    expect(pageInPalette, findsNothing);
  });

  testWidgets("a result deleted while the search is open keeps its row", (
    tester,
  ) async {
    final document = realmDocument(tags: [tag("Red Dragon")]);
    final removed = skir.ResourceId(value: "tag:removed");
    final panel = await tester.showComponent(
      SizedBox(
        width: 600,
        child: AuthoredResourceSearchResult(
          document: document,
          issues: ResourceIssues.evaluate(document: document),
          resource: removed,
          row: SearchResultRowContext(
            result: SearchResult(
              id: removed.value,
              type: authoringResourceSearchResultType,
              payload: removed,
            ),
            selected: false,
            focused: false,
            loading: false,
            onTap: () {},
          ),
          role: skir.PresentationRole.resourceSearchResult,
          density: SearchResultDensity.row,
          fallbackLabel: "Removed resource",
        ),
      ),
    );

    expect(panel.shows("Removed resource"), isTrue);
    expect(panel.shows("Unavailable"), isTrue);
  });

  testWidgets("a resource without one clear presentation says why", (
    tester,
  ) async {
    final document = ExampleRealm.document;
    final page = ExampleRealm.named
        .firstWhere((it) => it.$1.endsWith(": Arrival at the quay"))
        .$2;
    final selected = document.catalog.selectPresentation(
      document.resource(page)!.configuration,
      skir.PresentationRole.resourceSearchResult,
    ) as SelectedEditorPresentation;

    AuthoringDocument withCatalog(skir.EditorCatalog catalog) =>
        document.copyWith(catalog: CheckedEditorCatalog(catalog));

    Future<PanelDriver> showWith(AuthoringDocument doc) => tester.showComponent(
      SizedBox(
        width: 600,
        child: AuthoredResourceSearchResult(
          document: doc,
          issues: ResourceIssues.evaluate(document: doc),
          resource: page,
          row: SearchResultRowContext(
            result: SearchResult(
              id: page.value,
              type: authoringResourceSearchResultType,
              payload: page,
            ),
            selected: false,
            focused: false,
            loading: false,
            onTap: () {},
          ),
          role: skir.PresentationRole.resourceSearchResult,
          density: SearchResultDensity.row,
          fallbackLabel: "Arrival at the quay",
        ),
      ),
    );

    final ambiguousSnapshot = document.catalog.snapshot.toMutable()
      ..presentations = [
        ...document.catalog.snapshot.presentations,
        (selected.descriptor.toMutable()
              ..id = skir.PresentationId(
                namespace: "test",
                name: "rival_search_result",
              ))
            .toFrozen(),
      ];
    var panel = await showWith(withCatalog(ambiguousSnapshot.toFrozen()));
    expect(panel.shows("Arrival at the quay"), isTrue);
    expect(panel.shows("The search result presentation is ambiguous"), isTrue);

    final unavailableSnapshot = document.catalog.snapshot.toMutable()
      ..presentationMaterials = [
        for (final material in document.catalog.snapshot.presentationMaterials)
          if (material != selected.material) material,
      ];
    panel = await showWith(withCatalog(unavailableSnapshot.toFrozen()));
    expect(panel.shows("Arrival at the quay"), isTrue);
    expect(
      panel.shows("The search result presentation is unavailable"),
      isTrue,
    );
  });
}

/// How the panel names showing the resources as a full list, and leaving it.
const _showResources = "Show only Resources";
const _showAll = "Back to all results";

const _orderNotice = "The order of the resources changed";

/// Runs [body] in the global search for "acme", which finds two resources and the
/// organization.
Future<void> _inAcmeSearch(
  WidgetTester tester,
  Future<void> Function(PanelDriver panel) body,
) async {
  final panel = await tester.pumpPanel([
    signedIn(ada, organization: acme),
    realm(tags: [tag("Acme 1"), tag("Acme 2")]),
  ]);
  try {
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.queryBar.type("acme");
    await tester.pump(_answered);
    await panel.settle();
    await body(panel);
  } on Object {
    await tester.pumpWidget(const SizedBox.shrink());
    rethrow;
  }
}

/// Runs [body] in the global search showing three monsters, with "Monster 101"
/// focused and selected, after someone else renamed the first to
/// "Monster 999".
Future<void> _inReorderedSearch(
  WidgetTester tester,
  Future<void> Function(PanelDriver panel) body,
) async {
  final monsters = [
    for (final number in [100, 101, 102]) tag("Monster $number"),
  ];
  final panel = await tester.pumpPanel([
    signedIn(ada, organization: acme),
    realm(tags: monsters),
  ]);
  try {
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.queryBar.type("monster");
    await tester.pump(_answered);
    await panel.settle();
    await panel.search.result("Monster 101").focus();
    await panel.press(LogicalKeyboardKey.space);

    panel.world.requireRealm.remoteChange(
      (edit) => edit.set(
        authoredFieldLocation(monsters.first.tagId, ["name"]),
        skir.DataValue.wrapStringValue("Monster 999"),
      ),
    );
    await panel.settle();
    await body(panel);
  } on Object {
    await tester.pumpWidget(const SizedBox.shrink());
    rethrow;
  }
}

/// Runs [body] in the global search after it found the 230 resources
/// "Monster 100" to "Monster 329".
///
/// A failure takes the panel down before it is reported. The test framework
/// writes out the whole widget tree for a failure, and a list this long can
/// make that take gigabytes.
Future<void> _inMonsterSearch(
  WidgetTester tester,
  Future<void> Function(PanelDriver panel) body,
) async {
  try {
    await body(await _searchMonsters(tester));
  } on Object {
    await tester.pumpWidget(const SizedBox.shrink());
    rethrow;
  }
}

Future<PanelDriver> _searchMonsters(WidgetTester tester) async {
  final panel = await tester.pumpPanel([
    signedIn(ada, organization: acme),
    realm(
      tags: [
        for (var number = 100; number < 330; number++) tag("Monster $number"),
      ],
    ),
  ]);
  await panel.pressPrimary(LogicalKeyboardKey.keyK);
  await panel.queryBar.type("monster");
  await tester.pump(_answered);
  await panel.settle();
  return panel;
}

extension on PanelDriver {
  /// Whether the monsters [numbers] stand below each other in this order.
  bool topDown(List<String> numbers) =>
      [for (final number in numbers) search.result("Monster $number").rect.top]
          .isSorted((above, below) => above.compareTo(below));

  /// Where each read of the search for the monsters started.
  List<int> get monsterRanges => [
    for (final read in world.requireRealm.collectionReads)
      if (read.search == "monster") read.range.from,
  ];

  /// Drags the results by [by] at a time until the row [label] is on screen;
  /// fails once dragging moves nothing any more, or after [_mostDrags].
  Future<void> scrollResultsTo(String label, {required double by}) async {
    final results = find.byType(SearchTreeResults);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: results, matching: find.byType(Scrollable)).first,
        )
        .position;
    for (var drags = 0; drags < _mostDrags; drags++) {
      if (search.result(label).isShown) return;
      final before = position.pixels;
      await tester.drag(results, Offset(0, by));
      await settle();
      if (position.pixels == before) break;
    }
    if (!search.result(label).isShown) {
      fail("Scrolling never reached $label");
    }
  }
}

/// More than the whole list takes.
const _mostDrags = 80;

const _scrollTimeout = Timeout(Duration(minutes: 2));

/// Longer than the search waits for further typing.
const _answered = Duration(milliseconds: 200);
