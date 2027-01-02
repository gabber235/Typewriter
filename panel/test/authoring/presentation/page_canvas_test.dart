import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

skir.ResourceId _named(String name) =>
    ExampleRealm.named.firstWhere((it) => it.$1.endsWith(": $name")).$2;

final began = DateTime(2026, 12, 29, 12);

final _page = _named("Arrival at the quay");

final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

/// The page canvas on the real definitions of the engine.
void main() {
  Future<PanelDriver> openPage(
    WidgetTester tester, {
    AuthoringDocument? content,
    PlayerXRay? xray,
    ValueNotifier<PlayerXRay>? told,
    Size? size,
    skir.ResourceId? on,
    bool motion = false,
  }) async {
    final seen = told ?? (xray == null ? null : ValueNotifier(xray));
    final document = content ?? ExampleRealm.document;
    final panel = await tester.pumpPanel(
      [
        if (size != null) window(size),
        signedIn(ada, organization: acme),
        exampleRealm(content: document),
        if (seen != null) ...[
          playersOnline(const ["Steve"]),
          remembersPlayer("Steve"),
          _Tells(seen),
        ],
      ],
      at: PanelLocation.route(
        const RealmRouteTree().surface(_scope, document.open(on ?? _page)),
      ),
      motion: motion,
    );
    await panel.eventually(() => find.byType(Graph).evaluate().isNotEmpty);
    return panel;
  }

  Set<skir.ResourceId> after(PanelDriver panel, String entry) => {
    for (final link in panel.workingDocument.links)
      if (link.first == _named(entry)) link.second,
  };
  Finder handle(String start) => find.byWidgetPredicate(
    (it) => it is Semantics && (it.properties.label ?? "").startsWith(start),
  );

  Future<TestGesture> mouseOn(PanelDriver panel, String entry) async {
    final mouse = await panel.tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(panel.graph.rectOf(entry).center);
    await panel.settle();
    return mouse;
  }

  Future<void> draw(PanelDriver panel, String from, Offset to) async {
    final mouse = await mouseOn(panel, from);
    final start = panel.tester.getCenter(
      handle("Drag to connect triggers").first,
    );
    await mouse.moveTo(start);
    await mouse.down(start);
    for (var step = 1; step <= 8; step++) {
      await mouse.moveTo(Offset.lerp(start, to, step / 8)!);
      await panel.tester.pump();
    }
    await mouse.up();
    await panel.settle();
  }

  testWidgets("the page stays as it is built while the inspector slides open", (
    tester,
  ) async {
    final panel = await openPage(
      tester,
      size: const Size(1600, 900),
      motion: true,
    );
    double width() => tester.getSize(find.byType(Graph)).width;
    final built = <Type>{};
    debugOnRebuildDirtyWidget = (element, _) =>
        built.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    panel.container
        .read(selectionProvider.notifier)
        .select(
          AuthoringResourceIdentifier.inScope(_scope, _named("calm_sea")),
        );
    // What is selected looks different and offers other actions at once.
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    built.clear();
    final start = width();
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;

    expect(width(), lessThan(start - 100));
    expect(
      built.intersection({
        Selector,
        PortablePresentationNodeRenderer,
        GraphToolbar,
        ActionRow,
      }),
      isEmpty,
    );
  });

  testWidgets("a card tells what its entry is about: words, a formula as it "
      "is written, a count, or the event it waits for", (tester) async {
    // The font of tests is so wide that a name would take the second line.
    tester.platformDispatcher.textScaleFactorTestValue = 0.7;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openPage(tester);

    for (final (name, summary) in [
      ("Calm sea", "The sea is calm tonight. Too calm."),
      ("Welcome", r"Welcome ashore. You carry ${coins} coins."),
      ("Weather", "2 ways on"),
      ("Steps ashore", "On player join"),
    ]) {
      final card = find.ancestor(
        of: find.text(name),
        matching: find.byType(ResourceNode),
      );
      expect(
        find.descendant(of: card, matching: find.text(summary)),
        findsOneWidget,
        reason: name,
      );
    }
  });

  testWidgets("a line drawn from one card to another connects them, and undo "
      "takes it back", (tester) async {
    final panel = await openPage(tester);
    final before = after(panel, "ask_about_the_light");

    await draw(
      panel,
      "Ask about the light",
      panel.graph.rectOf("Calm sea").center,
    );
    expect(after(panel, "ask_about_the_light"), contains(_named("calm_sea")));

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect(after(panel, "ask_about_the_light"), before);
  });

  testWidgets("a line drawn to the ground creates what comes next in one step "
      "that undo takes back", (tester) async {
    final panel = await openPage(tester);
    final before = after(panel, "ask_about_the_light");
    final entries = panel.workingDocument.entries.length;
    final last = panel.graph.rectOf("Ask about the light");

    await draw(
      panel,
      "Ask about the light",
      last.center - Offset(0, last.height * 3),
    );
    expect(panel.queryBar.filters, [
      "Page: Arrival at the quay",
      "Type: Triggerable",
      "Action: Create",
    ], reason: "neither an event nor a note can follow a line");
    await panel.queryBar.type("random gate");
    await panel.settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();

    expect(panel.workingDocument.entries, hasLength(entries + 1));
    expect(after(panel, "ask_about_the_light"), hasLength(before.length + 1));

    // Its name is being typed, and undo there is about the text.
    await panel.press(LogicalKeyboardKey.escape);
    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect(panel.workingDocument.entries, hasLength(entries));
    expect(after(panel, "ask_about_the_light"), before);
  });

  testWidgets(
    "New element opens the main search on what the page can hold, and "
    "what is chosen lands on the page",
    (tester) async {
      final panel = await openPage(tester);
      final inPage = panel.workingDocument.relations.children[_page]!.length;

      await panel.tapOn(find.text("New element"));

      expect(panel.queryBar.filters, [
        "Page: Arrival at the quay",
        "Action: Create",
      ]);
      expect(panel.search.result("Welcome").isShown, isFalse);
      await panel.queryBar.type("random gate");
      await panel.settle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await panel.settle();
      expect(
        panel.workingDocument.relations.children[_page],
        hasLength(inPage + 1),
      );
    },
  );

  testWidgets("a new element stands on the page at once, selected, with its "
      "name ready to type", (tester) async {
    final panel = await openPage(tester);
    final before = panel.workingDocument.entries.keys.toSet();

    await panel.tapOn(find.text("New element"));
    await panel.queryBar.type("potion effect");
    await panel.settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();

    final created = panel.workingDocument.entries.keys
        .toSet()
        .difference(before)
        .single;
    expect(find.byType(PaletteContent), findsNothing);
    expect(panel.container.read(selectionProvider), [
      isA<AuthoringResourceIdentifier>().having(
        (selected) => selected.resourceId,
        "resource",
        created,
      ),
    ]);
    tester.testTextInput.enterText("Glow in the dark");
    await panel.settle();
    await panel.press(LogicalKeyboardKey.tab);
    await panel.settle();
    expect(
      panel.workingDocument.catalog
          .appearanceOf(panel.workingDocument.resource(created)!)
          .label,
      "Glow in the dark",
    );
    expect(
      tester
          .getRect(find.byType(ResourceSurface))
          .contains(panel.graph.rectOf("Glow in the dark").center),
      isTrue,
      reason: "it stands where the person looks",
    );
  });

  Future<skir.ResourceId> createElement(PanelDriver panel) async {
    final before = panel.workingDocument.entries.keys.toSet();
    await panel.tapOn(find.text("New element"));
    await panel.queryBar.type("potion effect");
    await panel.settle();
    await panel.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();
    return panel.workingDocument.entries.keys.toSet().difference(before).single;
  }

  testWidgets("a new element without a name is as large as every other card "
      "and shows its kind", (tester) async {
    final panel = await openPage(tester);

    final created = await createElement(panel);

    final kind = panel.workingDocument.catalog.typeSelectionName(
      panel.workingDocument.resource(created)!.configuration,
    );
    final card = panel.graph.rectOf(kind);
    final other = panel.graph.rectOf("Welcome");
    expect(card.width, moreOrLessEquals(other.width));
    expect(card.height, moreOrLessEquals(other.height));
  });

  for (final (name, size) in const [
    ("phone", Size(390, 844)),
    ("desktop", desktopWindow),
  ]) {
    testWidgets("a card that is clicked at the edge comes free of everything "
        "around it on a $name", (tester) async {
      final panel = await openPage(tester, size: size);
      Rect graph() => tester.getRect(find.byType(Graph));
      await panel.graph.bring(
        "Welcome",
        Offset(graph().width - 60, graph().height / 2),
      );
      final seen = panel.graph.rectOf("Welcome").intersect(graph());

      await tester.tapAt(seen.center);
      await panel.settle();

      expect(panel.container.read(selectionProvider), hasLength(1));
      final card = panel.graph.rectOf("Welcome");
      expect(graph().expandToInclude(card), graph());
      expect(card.overlaps(tester.getRect(find.byType(PageAction))), isFalse);
      for (final pane in panel.inspector.panes) {
        expect(card.overlaps(pane), isFalse, reason: "$card under $pane");
      }
    });
  }

  for (final large in [false, true]) {
    testWidgets("a new element lies free in the view of a phone, beside the "
        "main button${large ? ", with large text" : ""}", (tester) async {
      if (large) {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final panel = await openPage(
        tester,
        size: const Size(390, 844),
        on: _named("Rounds of the watch"),
      );
      Offset fromCorner() =>
          tester.getRect(find.byType(Graph)).bottomRight -
          tester.getRect(find.byType(PageAction)).bottomRight;
      final corner = fromCorner();

      final Rect card;
      if (large) {
        final before = panel.workingDocument.entries.length;
        panel.container.read(selectionProvider.notifier).selectAll([
          AuthoringResourceIdentifier.inScope(_scope, _named("every_minute")),
        ]);
        await panel.settle();
        await panel.graph.shiftPress(LogicalKeyboardKey.keyD);
        expect(panel.workingDocument.entries, hasLength(before + 1));
        final copy = panel.container.read(selectionProvider).single;
        card = tester.getRect(
          find.descendant(
            of: find.byType(Graph),
            matching: find.byWidgetPredicate(
              (it) => it is SelectableScope && it.id == copy,
            ),
          ),
        );
      } else {
        final created = await createElement(panel);
        final kind = panel.workingDocument.catalog.typeSelectionName(
          panel.workingDocument.resource(created)!.configuration,
        );
        card = panel.graph.rectOf(kind);
      }
      final button = tester.getRect(find.byType(PageAction));
      final graph = tester.getRect(find.byType(Graph));
      expect(card.overlaps(button), isFalse, reason: "$card under $button");
      expect(graph.contains(card.topLeft), isTrue, reason: "$card in $graph");
      expect(graph.contains(card.bottomRight), isTrue);
      for (final pane in panel.inspector.panes) {
        expect(card.overlaps(pane), isFalse, reason: "$card under $pane");
      }
      expect(
        fromCorner(),
        offsetMoreOrLessEquals(corner),
        reason: "the button left its corner",
      );
    });
  }

  testWidgets("the header of a phone stays in the window with large text, also "
      "while a person types", (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final panel = await openPage(
      tester,
      size: const Size(390, 844),
      on: _named("Rounds of the watch"),
    );
    await panel.enterMode(const InsertMode());
    await panel.settle();

    final places = [
      for (final button in [
        PrimarySearchButton,
        RealmHistoryButton,
        RealmChangesButton,
      ])
        tester.getRect(find.byType(button)),
    ];
    for (final (index, place) in places.indexed) {
      expect(place.right, lessThanOrEqualTo(390), reason: "$places");
      if (index > 0) {
        expect(place.left, greaterThanOrEqualTo(places[index - 1].right));
      }
    }
  });

  testWidgets("a new element may stay without a name, and says what a name is "
      "for", (tester) async {
    final panel = await openPage(tester);
    final created = await createElement(panel);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await panel.settle();

    expect(
      panel.container
          .read(resourceIssuesProvider(panel.world.requireRealm.scope))
          .requireValue
          .currentFor(created),
      isEmpty,
    );
    final hint = find.text("Add a name");
    expect(
      tester.widget<Text>(hint).style!.color,
      isNot(InspectionName.styleOf(tester.element(hint))!.color),
      reason: "it does not look like a name",
    );
    expect(
      find.text("Give this entry a name to use it in formulas."),
      findsOne,
    );

    await panel.field("Name").type("Glow");
    await panel.press(LogicalKeyboardKey.tab);
    expect(
      find.text("Give this entry a name to use it in formulas."),
      findsNothing,
    );
  });

  testWidgets("one undo takes back a new element while its name is untouched", (
    tester,
  ) async {
    final panel = await openPage(tester);
    final created = await createElement(panel);

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    await panel.settle();

    expect(panel.workingDocument.resource(created), isNull);
  });

  testWidgets("once a name is typed, undo is about that text", (tester) async {
    final panel = await openPage(tester);
    final created = await createElement(panel);
    tester.testTextInput.enterText("Glow");
    await panel.settle();

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    await panel.settle();

    expect(panel.workingDocument.resource(created), isNotNull);
  });

  testWidgets("a creation that fails says what to do, without code words", (
    tester,
  ) async {
    final panel = await openPage(tester);
    panel.world.requireRealm.answerPrepareStep = (_) async =>
        throw StateError("scalar ValuePath(placement)");

    await panel.tapOn(find.text("New element"));
    await panel.queryBar.type("random gate");
    await panel.settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();

    expect(find.textContaining("could not be created"), findsOne);
    expect(find.textContaining("ValuePath"), findsNothing);
    expect(find.textContaining("Bad state"), findsNothing);
    final copied = tester.recordClipboard();
    await panel.tapOn(find.text("Copy support details"));
    expect(
      copied.lastOrNull,
      allOf(contains("Reason: StateError"), isNot(contains("ValuePath"))),
    );
    expect(panel.shows("Support details copied"), isTrue);
  });

  testWidgets(
    "without its filter the search that New element opened finds what "
    "exists too",
    (tester) async {
      final panel = await openPage(tester);
      await panel.tapOn(find.text("New element"));

      await panel.queryBar.removeFilter("Action: Create");
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();

      expect(panel.queryBar.filters, ["Page: Arrival at the quay"]);
      expect(panel.search.result("Welcome").isShown, isTrue);
    },
  );

  for (final motion in [true, false]) {
    testWidgets("what gets selected from elsewhere while it is out of sight "
        "comes to the middle, also when the inspector opens beside it "
        "(${motion ? "with" : "without"} motion)", (tester) async {
      final panel = await openPage(tester, motion: motion);
      final graph = find.byType(Graph);
      final card = find.ancestor(
        of: find.descendant(of: graph, matching: find.text("Welcome")),
        matching: find.byType(ResourceNode),
      );
      expect(card, findsOneWidget);
      for (var i = 0; i < 6; i++) {
        await panel.graph.pan(
          const Offset(-300, 0),
          from: const Offset(0, -250),
        );
      }
      expect(card, findsNothing);
      final before = tester.getSize(graph);

      await panel.selectAll([
        AuthoringResourceIdentifier.inScope(_scope, _named("welcome")),
      ]);

      expect(tester.getSize(graph).width, lessThan(before.width));
      final off = tester.getCenter(card) - tester.getCenter(graph);
      expect(off.distance, lessThan(1));
    });
  }

  testWidgets("what floats over the page lets a card through", (tester) async {
    final panel = await openPage(tester);
    final page = tester.getRect(find.byType(ResourceSurface));
    final action = tester.getCenter(find.byType(PageAction));
    final path = Offset(page.center.dx, page.bottom - 20);
    final saves = panel.world.requireRealm.saves.length;
    Rect other() => panel.graph.rectOf("Welcome");
    GraphGridRect placed() => panel.workingDocument
        .resource(_named("calm_sea"))!
        .graphRect(panel.workingDocument.catalog)!;
    final from = placed();

    final gesture = await panel.graph.grab("Calm sea");
    await gesture.moveBy(const Offset(0, 25));
    await tester.pump();
    final before = other();
    await gesture.moveTo(path);
    for (var frame = 0; frame < 50; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(other().top, lessThan(before.top - 100));

    await gesture.moveTo(action);
    await tester.pump();
    await tester.pump();
    await gesture.moveBy(const Offset(1, 0));
    await gesture.up();
    await panel.eventually(() => panel.world.requireRealm.saves.length > saves);
    expect(placed().x, greaterThan(from.x));
    expect(placed().y, greaterThan(from.y));
  });

  testWidgets("a card dragged elsewhere keeps its place on the page", (
    tester,
  ) async {
    final panel = await openPage(tester);
    GraphGridRect place() => panel.workingDocument
        .resource(_named("calm_sea"))!
        .graphRect(panel.workingDocument.catalog)!;
    final before = place();
    final width = panel.graph.rectOf("Calm sea").width;

    await panel.graph.drag("Calm sea", Offset(0, -width));

    expect(place().x, before.x);
    expect(place().y, lessThan(before.y));
  });

  testWidgets("the form of a card tells where a chain begins and where it "
      "chooses", (tester) async {
    await openPage(tester);
    ResourceFlow flowOf(String name) => tester
        .widgetList<ResourceNode>(find.byType(ResourceNode))
        .firstWhere((it) => it.appearance.label == name)
        .flow;
    expect(flowOf("steps_ashore"), ResourceFlow.begins);
    expect(flowOf("welcome"), ResourceFlow.goesOn);
    expect(flowOf("weather"), ResourceFlow.chooses);
  });

  testWidgets("where an entry goes when all is well leaves from its middle, in "
      "the order its type writes its links", (tester) async {
    final panel = await openPage(tester);
    final outlets = panel.workingDocument.linkOutletsOf(_named("welcome"));
    expect([for (final it in outlets) it.name], ["triggers", "refused"]);
    final names = [for (final it in outlets) it.name];
    expect(outletPlace("triggers", among: names), 0.5);
    expect(outletPlace("refused", among: names), lessThan(0.3));
  });

  testWidgets("only the ways a chain can go are lines, not what a formula "
      "reads of another entry", (tester) async {
    final panel = await openPage(tester);
    final document = panel.workingDocument;
    final drawn = {for (final link in document.drawnLinks) link};
    expect(
      document.links.where((link) => !drawn.contains(link)),
      isNotEmpty,
      reason: "the example reads what other entries gave",
    );

    final lines = tester.widget<Graph>(find.byType(Graph)).data.edges;
    expect(lines, isNotEmpty);
    for (final line in lines) {
      expect(line.source, isNot(line.target));
      expect(
        drawn.any(
          (link) =>
              link.first.value == line.source.id &&
              link.second.value == line.target.id,
        ),
        isTrue,
      );
    }
    expect(find.byType(GraphLinkHandle), findsNWidgets(lines.length));
  });

  testWidgets("a page without entries says how it begins", (tester) async {
    final edit = AuthoringEdit.fromDocument(ExampleRealm.document);
    for (final entry
        in ExampleRealm.document.relations.ownedBy(_page).toList()) {
      edit.delete(entry);
    }
    final panel = await openPage(tester, content: edit.toDocument());

    expect(panel.shows("Nothing here yet"), isTrue);
  });

  /// Steve joined, and was greeted a moment later.
  XRayPath joined({String run = "1", bool failed = false}) => XRayPath(
    trigger: XRayTrigger(entry: _named("steps_ashore"), event: "join"),
    run: run,
    moments: [
      XRayMoment(
        id: "1",
        entry: _named("steps_ashore"),
        at: began,
        told: "Steve joined",
      ),
      XRayMoment(
        id: "2",
        entry: _named("welcome"),
        causes: const {"1"},
        at: began.add(const Duration(milliseconds: 100)),
        until: began.add(const Duration(milliseconds: 4100)),
        failed: failed,
        told: "Welcome ashore",
        gave: const {"player.name": "Steve"},
      ),
    ],
  );
  GraphTrail trailOf(WidgetTester tester) =>
      tester.widget<Graph>(find.byType(Graph)).trail!;

  testWidgets("a followed player outlines the way they went, and lights what "
      "is so now", (tester) async {
    tester.reduceMotion();
    final panel = await openPage(
      tester,
      xray: PlayerXRay(
        states: [XRayState(entry: _named("storm_warning"), holds: true)],
        paths: [joined()],
      ),
    );

    expect(panel.shows("Steve joined"), isTrue);
    expect(panel.shows("Welcome ashore"), isTrue);
    final trail = trailOf(tester);
    expect(trail.lines, hasLength(1));
    GraphGlow glowOf(String name) =>
        trail.elements[GraphIdentifier(_named(name).value)]!;
    expect(glowOf("welcome"), const GraphGlow(fresh: 1));
    expect(glowOf("storm_warning"), const GraphGlow(steady: 1));
  });

  testWidgets(
    "a card tells what it is to the player in the words of its type",
    (tester) async {
      tester.reduceMotion();
      XRayState audience(String name, {required bool holds}) =>
          XRayState(entry: _named(name), holds: holds);
      final panel = await openPage(
        tester,
        on: _named("Who is where"),
        xray: PlayerXRay(
          states: [
            audience("in_the_harbour", holds: true),
            audience("regulars", holds: false),
          ],
        ),
      );
      expect(find.text("Inside"), findsOneWidget);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text("Regulars")));
      await tester.pump(const Duration(seconds: 1));
      await panel.settle();
      expect(find.text("Outside"), findsOneWidget);
    },
  );

  testWidgets("pointing at a card tells what happened there, and the card "
      "keeps its own tip to itself", (tester) async {
    tester.reduceMotion();
    final panel = await openPage(tester, xray: PlayerXRay(paths: [joined()]));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("Welcome").first));
    // A tip waits a moment before it comes.
    await tester.pump(const Duration(seconds: 1));
    await panel.settle();

    expect(find.textContaining("took 4 s"), findsOneWidget);
    expect(find.text("0.1 s after Steps ashore"), findsOneWidget);
    expect(find.text("Steve"), findsWidgets);
    // Under the card and in the tip.
    expect(find.text("Welcome ashore"), findsNWidgets(2));
  });

  testWidgets("a card that is not so for the player says why", (tester) async {
    tester.reduceMotion();
    final panel = await openPage(
      tester,
      xray: PlayerXRay(
        states: [
          XRayState(
            entry: _named("calm_sea"),
            holds: false,
            told: "visits is 4, and has to be 10",
          ),
        ],
      ),
    );
    expect(trailOf(tester).elements, isEmpty);

    final mouse = await mouseOn(panel, "Calm sea");
    addTearDown(mouse.removePointer);
    await tester.pump(const Duration(seconds: 1));
    await panel.settle();
    expect(find.text("Not true for Steve now"), findsOneWidget);
    expect(find.text("visits is 4, and has to be 10"), findsOneWidget);
  });

  testWidgets("clearing takes the outlines away and leaves what is so now, "
      "also after another page", (tester) async {
    tester.reduceMotion();
    final panel = await openPage(
      tester,
      xray: PlayerXRay(
        states: [XRayState(entry: _named("storm_warning"), holds: true)],
        paths: [joined()],
      ),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await panel.press(LogicalKeyboardKey.keyX);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(trailOf(tester).elements.keys, [
      GraphIdentifier(_named("storm_warning").value),
    ]);

    await panel.tapOn(find.text("The keeper's request").first);
    await panel.tapOn(find.text("Arrival at the quay").first);
    expect(panel.shows("Steve joined"), isFalse);
    expect(trailOf(tester).elements, hasLength(1));
  });

  testWidgets("a page is as dark as a film only while something shows on it", (
    tester,
  ) async {
    tester.reduceMotion();
    double film() =>
        tester.widget<GraphTrailLight>(find.byType(GraphTrailLight)).film;
    final panel = await openPage(tester, xray: PlayerXRay(paths: [joined()]));
    expect(film(), 1);

    await panel.tapOn(find.text("Clear").last);
    expect(film(), 0);
    expect(
      tester.widget<GraphSurface>(find.byType(GraphSurface)).light.now.open,
      isNull,
      reason: "no card is paler than another when none is lit",
    );
    expect(panel.shows("X-ray is on, nothing to show"), isTrue);
  });

  testWidgets("one path is cleared where it begins", (tester) async {
    tester.reduceMotion();
    final other = XRayPath(
      trigger: XRayTrigger(entry: _named("ask_about_the_light"), event: "asks"),
      run: "2",
      moments: [
        XRayMoment(
          id: "1",
          entry: _named("ask_about_the_light"),
          at: began,
          told: "Asked the keeper",
        ),
      ],
    );
    final panel = await openPage(
      tester,
      xray: PlayerXRay(paths: [joined(), other]),
    );

    await panel.tapOn(
      find.bySemanticsLabel("Clear what began at Steps ashore"),
    );
    expect(panel.shows("Welcome ashore"), isFalse);
    expect(panel.shows("Asked the keeper"), isTrue);
  });

  testWidgets("a path that goes on elsewhere leads there", (tester) async {
    tester.reduceMotion();
    final path = joined();
    final panel = await openPage(
      tester,
      xray: PlayerXRay(
        paths: [
          path.copyWith(
            moments: [
              ...path.moments,
              XRayMoment(
                id: "3",
                entry: _named("pay_reward"),
                causes: const {"2"},
                at: began,
                told: "Paid the keeper",
              ),
            ],
          ),
        ],
      ),
    );

    await panel.tapOn(find.text("On to The keeper's request"));
    expect(panel.shows("Paid the keeper"), isTrue);
    expect(panel.shows("From Arrival at the quay"), isTrue);
  });

  group("a replay", () {
    XRayPath acrossPages() {
      final path = joined();
      return path.copyWith(
        moments: [
          ...path.moments,
          XRayMoment(
            id: "3",
            entry: _named("pay_reward"),
            causes: const {"2"},
            at: began.add(const Duration(seconds: 10)),
            told: "Paid the keeper",
          ),
        ],
      );
    }

    Future<PanelDriver> replayed(
      WidgetTester tester, {
      ValueNotifier<PlayerXRay>? told,
      bool phone = false,
    }) async {
      tester.reduceMotion();
      final panel = await openPage(
        tester,
        size: phone ? const Size(390, 844) : null,
        told: told ?? ValueNotifier(PlayerXRay(paths: [acrossPages()])),
      );
      await panel.tapOn(
        find.bySemanticsLabel("Replay what began at Steps ashore"),
      );
      return panel;
    }

    testWidgets("begins beside Clear and shows only the first event", (
      tester,
    ) async {
      final panel = await replayed(tester);

      expect(find.byType(XRayReplayBar), findsOne);
      expect(panel.shows("1 of 3"), isTrue);
      expect(panel.shows("Steve joined"), isTrue);
      expect(panel.shows("Welcome ashore"), isFalse);
    });

    testWidgets("goes from event to event by keyboard, onto the next page and "
        "back", (tester) async {
      final panel = await replayed(tester);
      final bar = tester.getRect(find.byType(XRayReplayBar));

      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.shows("Welcome ashore"), isTrue);
      expect(panel.shows("2 of 3"), isTrue);
      await panel.press(LogicalKeyboardKey.keyL);
      expect(panel.shows("Paid the keeper"), isTrue);
      expect(panel.shows("3 of 3"), isTrue);
      expect(
        tester.getRect(find.byType(XRayReplayBar)),
        bar,
        reason: "nothing moves under the hand",
      );
      await panel.press(LogicalKeyboardKey.keyH);
      expect(panel.shows("Paid the keeper"), isFalse);
      expect(panel.shows("Welcome ashore"), isTrue);
      await panel.press(LogicalKeyboardKey.arrowLeft);
      expect(panel.shows("1 of 3"), isTrue);
    });

    for (final phone in [false, true]) {
      testWidgets(
        phone ? "has one row on a phone" : "has a row for each page",
        (tester) async {
          Set<double> rows() => {
            for (final event in tester.widgetList<TimelinePlaneChild>(
              find.descendant(
                of: find.byType(XRayReplayBar),
                matching: find.byType(TimelinePlaneChild),
              ),
            ))
              event.rect.top,
          };
          await replayed(tester, phone: phone);
          expect(rows(), hasLength(phone ? 1 : 2));
        },
      );
    }

    testWidgets("starts to play when it opens", (tester) async {
      final panel = await openPage(
        tester,
        xray: PlayerXRay(paths: [acrossPages()]),
        motion: true,
      );
      await tester.tap(
        find.bySemanticsLabel("Replay what began at Steps ashore"),
      );
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(panel.shows("1 of 3"), isFalse);
      await panel.press(LogicalKeyboardKey.escape);
    });

    testWidgets("builds no card again as it goes from event to event", (
      tester,
    ) async {
      final panel = await replayed(tester);
      List<Widget> cards() =>
          tester.widgetList(find.byType(AuthoredGraphItem)).toList();
      final before = cards();
      expect(before, isNotEmpty);

      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.shows("Welcome ashore"), isTrue);
      final after = cards();
      expect(after, hasLength(before.length));
      for (final (index, card) in after.indexed) {
        expect(card, same(before[index]));
      }
    });

    testWidgets("keeps saying that the beginning is gone, and why", (
      tester,
    ) async {
      final panel = await replayed(
        tester,
        told: ValueNotifier(
          PlayerXRay(paths: [acrossPages().copyWith(cut: true)]),
        ),
      );
      final gone = find.bySemanticsLabel("The beginning is gone");
      expect(gone, findsOne);

      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(gone, findsOne);
      await panel.tapOn(gone);
      expect(
        find.textContaining(
          "the last ${skir.evidenceKept.records} events of a player are kept",
        ),
        findsOne,
      );
    });

    testWidgets("can be closed at every width and size of text, also when it "
        "offers another run", (tester) async {
      final room = ValueNotifier((320.0, 1.0));
      addTearDown(room.dispose);
      final replay = XRayReplay.of(
        RememberedPath(path: acrossPages().copyWith(cut: true)),
        pageOf: ExampleRealm.document.relations.ownerOf,
        still: true,
      ).copyWith(again: true);
      addTearDown(replay.position.end);
      await tester.pumpPanel(
        [
          signedIn(ada, organization: acme),
          exampleRealm(content: ExampleRealm.document),
        ],
        at: PanelLocation.component(
          ValueListenableBuilder(
            valueListenable: room,
            builder: (context, room, _) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(room.$2)),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: SizedBox(
                  width: room.$1,
                  child: XRayReplayBar(
                    scope: _scope,
                    replay: replay,
                    onClose: () {},
                    onAgain: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final text in const [1.0, 1.3, 2.0]) {
        for (final width in const [320.0, 350.0, 390.0, 451.0, 700.0, 1100.0]) {
          room.value = (width, text);
          await tester.pumpAndSettle();
          final reason = "$width wide with text of $text";
          for (final label in const [
            "Close the replay",
            "Happened again",
            "The beginning is gone",
          ]) {
            final button = find.bySemanticsLabel(label);
            expect(button.hitTestable(), findsOne, reason: "$label, $reason");
            expect(tester.getRect(button).right, lessThanOrEqualTo(width));
          }
          expect(
            tester.getSize(find.text("Steps ashore").first).width,
            greaterThan(60),
            reason: "the title, $reason",
          );
          expect(tester.takeException(), isNull, reason: reason);
        }
      }
    });

    testWidgets("answers its keys wherever the keyboard is, except while a "
        "person types", (tester) async {
      final panel = await replayed(tester);
      await tester.tapAt(panel.graph.rectOf("Calm sea").center);
      await panel.settle();

      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.shows("2 of 3"), isTrue);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.arrowLeft);
      expect(panel.shows("1 of 3"), isTrue);

      await panel.tapOn(find.text("Find a page"));
      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.shows("1 of 3"), isTrue);
      await panel.press(LogicalKeyboardKey.escape);
      expect(find.byType(XRayReplayBar), findsOne);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.escape);
      expect(find.byType(XRayReplayBar), findsNothing);
    });

    testWidgets("lets Space press the button that has the keyboard, and plays "
        "anywhere else", (tester) async {
      final panel = await replayed(tester);
      final position = tester
          .widget<XRayReplayBar>(find.byType(XRayReplayBar))
          .replay
          .position;
      void focus(Finder button) => Focus.of(
        tester.element(
          find.descendant(of: button, matching: find.byType(Text)).first,
        ),
      ).requestFocus();

      await tester.tapAt(panel.graph.rectOf("Calm sea").center);
      await panel.settle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(position.plays, isTrue, reason: "on a card");
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(position.plays, isFalse);

      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(position.plays, isTrue, reason: "on nothing");
      position.pause();
      await panel.settle();

      focus(find.bySemanticsLabel("Clear what began at Steps ashore"));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(position.plays, isFalse, reason: "on Clear");
      await panel.settle();
      expect(find.byType(XRayReplayBar), findsNothing);
    });

    testWidgets("closes with Space on its own button", (tester) async {
      final panel = await replayed(tester);
      final close = find.descendant(
        of: find.byType(XRayReplayBar),
        matching: find.byIcon(Icons.close_rounded),
      );
      Focus.of(tester.element(close)).requestFocus();
      await panel.settle();

      await panel.press(LogicalKeyboardKey.space);
      expect(find.byType(XRayReplayBar), findsNothing);
    });

    testWidgets("comes over the page, so no card moves", (tester) async {
      tester.reduceMotion();
      final panel = await openPage(
        tester,
        xray: PlayerXRay(paths: [acrossPages()]),
      );
      final before = panel.graph.rectOf("Steps ashore");
      await panel.tapOn(
        find.bySemanticsLabel("Replay what began at Steps ashore"),
      );
      expect(find.byType(XRayReplayBar), findsOne);
      expect(panel.graph.rectOf("Steps ashore"), before);
    });

    testWidgets("keeps the event in view above it", (tester) async {
      tester.reduceMotion();
      final panel = await openPage(
        tester,
        xray: PlayerXRay(paths: [acrossPages()]),
      );
      final start = panel.graph.rectOf("Steps ashore");
      // A person moved the page until the first card is at the bottom.
      await tester.dragFrom(
        start.topLeft - const Offset(30, 30),
        Offset(
          0,
          tester.getRect(find.byType(Graph)).bottom - start.bottom - 90,
        ),
      );
      await panel.settle();
      await panel.tapOn(
        find.bySemanticsLabel("Replay what began at Steps ashore"),
      );
      expect(
        panel.graph.rectOf("Steps ashore").bottom,
        lessThan(tester.getRect(find.byType(XRayReplayBar)).top),
      );
    });

    testWidgets("never moves the page below a finger that is on it", (
      tester,
    ) async {
      final panel = await replayed(tester);
      final graph = tester.getRect(find.byType(Graph));
      bool inView() => graph.overlaps(panel.graph.rectOf("Steps ashore"));
      await panel.press(LogicalKeyboardKey.arrowRight);

      final start = panel.graph.rectOf("Steps ashore");
      final finger = await tester.startGesture(
        start.topLeft - const Offset(30, 30),
      );
      for (var step = 0; step < 10; step++) {
        await finger.moveBy(Offset(0, -graph.height / 10));
        await tester.pump();
      }
      final held = panel.graph.rectOf("Steps ashore");
      expect(inView(), isFalse);

      await panel.press(LogicalKeyboardKey.arrowLeft);
      expect(panel.shows("1 of 3"), isTrue);
      expect(panel.graph.rectOf("Steps ashore"), held);
      await finger.moveBy(const Offset(0, -5));
      await panel.settle();
      expect(
        panel.graph.rectOf("Steps ashore"),
        rectMoreOrLessEquals(held.translate(0, -5), epsilon: 1),
      );

      await finger.up();
      await panel.settle();
      await panel.press(LogicalKeyboardKey.arrowRight);
      await panel.press(LogicalKeyboardKey.arrowLeft);
      expect(inView(), isTrue);
    });

    testWidgets("names where the run began, also on another page", (
      tester,
    ) async {
      final panel = await replayed(tester);
      await panel.press(LogicalKeyboardKey.escape);
      await panel.tapOn(find.text("The keeper's request").first);

      expect(
        find.bySemanticsLabel("Replay what began at Steps ashore"),
        findsOne,
      );
    });

    testWidgets("has room for a finger and says the time on a phone", (
      tester,
    ) async {
      tester.reduceMotion();
      final panel = await openPage(
        tester,
        size: const Size(390, 844),
        xray: PlayerXRay(paths: [acrossPages()]),
      );
      final replay = find.bySemanticsLabel("Replay what began at Steps ashore");
      final clear = tester.getRect(
        find.bySemanticsLabel("Clear what began at Steps ashore"),
      );
      final scale =
          tester.getRect(replay).height / tester.getSize(replay).height;
      expect(tester.getSize(replay).height, greaterThanOrEqualTo(44));
      expect(clear.height / scale, greaterThanOrEqualTo(43.9));
      expect(
        (tester.getRect(replay).left - clear.right).abs() / scale,
        greaterThan(11.9),
      );

      await panel.tapOn(replay);
      await panel.press(LogicalKeyboardKey.arrowRight);
      final time = find.descendant(
        of: find.byType(XRayReplayBar),
        matching: find.textContaining("later"),
      );
      expect(time, findsOne);
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(of: time, matching: find.byType(RichText)),
            )
            .didExceedMaxLines,
        isFalse,
      );
    });

    testWidgets("can be started with large text, clear of the small map", (
      tester,
    ) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.reduceMotion();
      final panel = await openPage(
        tester,
        xray: PlayerXRay(paths: [acrossPages()]),
      );
      final replay = find.bySemanticsLabel("Replay what began at Steps ashore");
      expect(replay.hitTestable(), findsOne);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(Aging).first).height,
        lessThan(110),
        reason: "its words are not one letter to a line",
      );

      // The note goes under the small map.
      final start = panel.graph.rectOf("Steps ashore");
      final graph = tester.getRect(find.byType(Graph));
      await tester.dragFrom(
        start.topLeft - const Offset(20, 30),
        Offset(0, graph.bottom - 250 - start.bottom),
      );
      await panel.settle();
      expect(replay.hitTestable(), findsOne);
    });

    testWidgets("puts New element away until it ends", (tester) async {
      final panel = await replayed(tester);
      expect(find.text("New element").hitTestable(), findsNothing);

      await panel.press(LogicalKeyboardKey.escape);
      expect(find.text("New element").hitTestable(), findsOne);
    });

    testWidgets("keeps its run when the same thing happens again, and goes to "
        "the new one when a person asks", (tester) async {
      final told = ValueNotifier(PlayerXRay(paths: [acrossPages()]));
      final panel = await replayed(tester, told: told);
      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.shows("Happened again"), isFalse);

      const later = Duration(minutes: 1);
      told.value = PlayerXRay(
        paths: [
          joined().copyWith(
            run: "later",
            moments: [
              for (final moment in joined().moments)
                moment.copyWith(at: moment.at.add(later)),
            ],
          ),
        ],
      );
      await panel.settle();
      expect(panel.shows("2 of 3"), isTrue);
      expect(panel.shows("Happened again"), isTrue);

      await panel.tapOn(find.text("Happened again"));
      expect(panel.shows("1 of 2"), isTrue);
      expect(panel.shows("Happened again"), isFalse);
    });

    testWidgets("ends with Escape and shows all of the run again", (
      tester,
    ) async {
      final panel = await replayed(tester);

      await panel.press(LogicalKeyboardKey.escape);
      expect(find.byType(XRayReplayBar), findsNothing);
      expect(panel.shows("Welcome ashore"), isTrue);
    });

    testWidgets("ends when its run is cleared, which clears it on every page", (
      tester,
    ) async {
      final panel = await replayed(tester);

      await panel.tapOn(
        find.bySemanticsLabel("Clear what began at Steps ashore"),
      );
      expect(find.byType(XRayReplayBar), findsNothing);
      expect(trailOf(tester).elements, isEmpty);
      await panel.tapOn(find.text("The keeper's request").first);
      expect(trailOf(tester).elements, isEmpty);
    });
  });

  group("a replay in motion", () {
    final other = ExampleRealm.document.relations.ownerOf(
      _named("pay_reward"),
    )!;
    final third = _named("Rounds of the watch");

    /// Goes from the first page to another one and back.
    XRayPath thereAndBack() {
      final path = joined();
      return path.copyWith(
        moments: [
          path.moments.first,
          XRayMoment(
            id: "there",
            entry: _named("pay_reward"),
            causes: const {"1"},
            at: began.add(const Duration(seconds: 1)),
          ),
          XRayMoment(
            id: "back",
            entry: _named("welcome"),
            causes: const {"there"},
            at: began.add(const Duration(seconds: 2)),
          ),
        ],
      );
    }

    Future<(PanelDriver, ReplayPosition)> replaying(WidgetTester tester) async {
      final path = thereAndBack();
      final panel = await openPage(
        tester,
        xray: PlayerXRay(paths: [path]),
        motion: true,
      );
      final replaying = xRayReplayingProvider(_scope);
      panel.container.read(replaying.notifier).open(path.trigger, still: false);
      return (panel, panel.container.read(replaying)!.position);
    }

    skir.ResourceId? open(PanelDriver panel) =>
        panel.container.read(routedResourceProvider(_scope));

    /// Goes on in small steps until the light is at the second event.
    Future<void> untilSecond(WidgetTester tester, ReplayPosition at) async {
      while (at.reached == 0) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(at.reached, 1);
    }

    testWidgets("lets a person keep the page they open, until they go on with "
        "it", (tester) async {
      final (panel, position) = await replaying(tester);
      expect(position.plays, isTrue);

      await panel.openSurface(third);
      await tester.pump(const Duration(seconds: 5));
      await panel.settle();
      expect(open(panel), third);
      expect(position.plays, isFalse);
      expect(position.reached, 0);

      position.stepBy(1);
      await panel.settle();
      expect(open(panel), other);
    });

    testWidgets("plays on from page to page by itself", (tester) async {
      final (panel, position) = await replaying(tester);
      final seen = <skir.ResourceId?>[open(panel)];
      while (position.plays) {
        await tester.pump(const Duration(milliseconds: 50));
        if (open(panel) != seen.last) seen.add(open(panel));
      }
      await panel.settle();
      expect(seen, [_page, other, _page]);
      expect(position.reached, 2);
    });

    testWidgets("lets a person go to a page while the light is on its way", (
      tester,
    ) async {
      final (panel, position) = await replaying(tester);
      position.stepBy(1);
      await tester.pump(const Duration(milliseconds: 40));
      expect(position.reached, 0);

      await panel.openSurface(third);
      expect(open(panel), third);
    });

    for (final (place, route) in [
      (
        "the home of the realm",
        const RealmRouteTree().surface(_scope, const SurfaceTarget.home()),
      ),
      (
        "the organization",
        OrganizationRoute(
          organizationId: acme.organizationId.id,
          children: const [ServicesRoute()],
        ),
      ),
    ]) {
      testWidgets("stops when a person goes to $place", (tester) async {
        final (panel, position) = await replaying(tester);
        await panel.container.read(appRouterProvider).navigate(route);
        await tester.pump(const Duration(milliseconds: 500));
        final there = open(panel);
        expect(there, isNot(anyOf(_page, other)));

        for (var frame = 0; frame < 50; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(open(panel), there);
        expect(find.byType(AuthoredGraphItem), findsNothing);
        expect(position.plays, isFalse);
        expect(position.reached, 0);
      });
    }

    testWidgets("opens the page of an event it was only passing when a person "
        "stops there", (tester) async {
      final (panel, position) = await replaying(tester);
      position.stepBy(1);
      await tester.pump(const Duration(milliseconds: 100));
      position.stepBy(1);
      await untilSecond(tester, position);
      expect(open(panel), _page);

      position.stepBy(-1);
      await panel.settle();
      expect(position.reached, 1);
      expect(open(panel), other);
    });

    testWidgets("opens the page of an event at which a finger catches it", (
      tester,
    ) async {
      final (panel, position) = await replaying(tester);
      position
        ..dragBy(0.3)
        ..letGo(10);
      await untilSecond(tester, position);
      expect(open(panel), _page);

      position.dragBy(0.01);
      await tester.pump(const Duration(milliseconds: 200));
      await panel.settle();
      expect(position.reached, 1);
      expect(open(panel), other);
      position.letGo(0);
      await panel.settle();
    });
  });

  testWidgets("the formulas of an entry know what they gave the followed "
      "player, and those of an entry that did not run know nothing", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await openPage(tester, xray: PlayerXRay(paths: [joined()]));
    FormulaWatcher? watcherOf(String entry) {
      final editor = find.byWidgetPredicate(
        (it) => it is AuthoredResourceEditor && it.resource == _named(entry),
      );
      final renderer = tester.widget<PortablePresentationRenderer>(
        find
            .descendant(
              of: editor,
              matching: find.byType(PortablePresentationRenderer),
            )
            .first,
      );
      return (renderer.host as PortableFormulaValuesHost).formulaWatcher(
        skir.ValueLocation(resource: _named(entry), path: editorRootPath),
      );
    }

    await tester.tap(find.text("Welcome").first);
    await panel.settle();
    final gave = watcherOf("welcome")!;
    const source = r'"Hi ${player.name}"';
    expect(await gave(source, const TextRange(start: 6, end: 17)), "Steve");
    expect(await gave(source, const TextRange(start: 6, end: 12)), isNull);

    await tester.tapAt(panel.graph.rectOf("Weather").center);
    await panel.settle();
    expect(watcherOf("weather"), isNull);
  });

  testWidgets("a page shows the path again after it was closed", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await openPage(tester, xray: PlayerXRay(paths: [joined()]));
    expect(panel.shows("Welcome ashore"), isTrue);

    await panel.tapOn(find.text("The keeper's request").first);
    expect(find.text("Welcome ashore"), findsNothing);
    await panel.tapOn(find.text("Arrival at the quay").first);

    expect(panel.shows("Welcome ashore"), isTrue);
  });
}

/// The game tells this of whoever is followed.
final class _Tells extends Trait {
  const _Tells(this.xray);

  final ValueNotifier<PlayerXRay> xray;

  @override
  Slot get slot => const Slot("x ray");

  @override
  String get description => "tells";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    playerXRayProvider.overrideWith((ref, arguments) {
      xray.addListener(ref.invalidateSelf);
      ref.onDispose(() => xray.removeListener(ref.invalidateSelf));
      return xray.value;
    }),
  );
}
