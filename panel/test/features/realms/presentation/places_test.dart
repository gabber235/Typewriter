import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final route = book("Route");
  final other = book("Harbour");
  final intro = page("Intro", book: route, chapter: "Act 1");
  final outro = page("Outro", book: route);
  final far = page("Far away", book: other);

  Future<PanelDriver> open(
    WidgetTester tester, {
    Size size = const Size(1600, 1000),
    bool motion = false,
  }) => tester.pumpPanel([
    signedIn(ada, organization: acme),
    realm(books: [route, other], pages: [intro, outro, far]),
    window(size),
  ], motion: motion);

  Future<void> go(PanelDriver panel, skir.ResourceId id) async {
    await panel.openSurface(id);
    await panel.settle();
  }

  String? place(PanelDriver panel) => panel.world.container
      .read(routedResourceProvider(panel.world.requireRealm.scope))
      ?.value;

  List<String?> kept(PanelDriver panel) => [
    for (final it in panel.world.container.read(
      keptPlacesProvider(panel.world.requireRealm.scope),
    ))
      it?.name,
  ];

  /// Pins where the person is at the number of [digit].
  Future<void> pin(PanelDriver panel, LogicalKeyboardKey digit) =>
      panel.graph.shiftPress(digit);

  Future<TestGesture> grab(WidgetTester tester, Offset at) async {
    final drag = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(25, 0));
    await tester.pump(const Duration(milliseconds: 50));
    return drag;
  }

  /// Holds [drag] over the row until its spots are open, and returns the middle
  /// of each.
  Future<List<Offset>> openSpots(WidgetTester tester, TestGesture drag) async {
    await drag.moveTo(tester.getCenter(find.byType(PlaceTray)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final spots = tester.widget<PlaceSpots>(find.byType(PlaceSpots)).layout;
    final from = tester.getTopLeft(find.byType(PlaceSpots));
    return [
      for (var index = 0; index < KeptPlaces.most; index++)
        from + spots.rectOf(index).center,
    ];
  }

  testWidgets("Shift with a number pins there, and the number goes there and "
      "back", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await pin(panel, LogicalKeyboardKey.digit3);
    await go(panel, far.pageId);
    expect(kept(panel), [null, null, "Intro"]);

    await panel.press(LogicalKeyboardKey.digit3);
    expect(place(panel), intro.pageId.value);
    await panel.press(LogicalKeyboardKey.digit3);
    expect(place(panel), far.pageId.value);

    await pin(panel, LogicalKeyboardKey.digit3);
    expect(kept(panel), [null, null, "Far away"]);
    expect(find.textContaining("instead of Intro"), findsOneWidget);
    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect(kept(panel), [null, null, "Intro"]);
  });

  testWidgets("the pin asks for a number and works with the pointer alone", (
    tester,
  ) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await tester.tap(find.byIcon(Icons.push_pin_outlined));
    await panel.settle();
    await tester.tap(find.bySemanticsLabel("Pin here as 4"));
    await panel.settle();
    expect(kept(panel), [null, null, null, "Intro"]);
    expect(find.byType(PlaceSpots), findsNothing);
    await go(panel, far.pageId);

    await tester.tap(
      find.descendant(of: find.byType(PlaceChip), matching: find.text("Intro")),
    );
    await panel.settle();
    expect(place(panel), intro.pageId.value);
  });

  testWidgets("the pin asks for a number the keyboard can give", (
    tester,
  ) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await tester.tap(find.byIcon(Icons.push_pin_outlined));
    await panel.settle();
    await panel.press(LogicalKeyboardKey.escape);
    expect(find.byType(PlaceSpots), findsNothing);
    expect(kept(panel), isEmpty);

    // The keyboard is back on the pin.
    await panel.press(LogicalKeyboardKey.enter);
    await panel.press(LogicalKeyboardKey.digit2);
    expect(kept(panel), [null, "Intro"]);
  });

  testWidgets("a page dragged over the row goes on exactly one number", (
    tester,
  ) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await pin(panel, LogicalKeyboardKey.digit2);

    final drag = await grab(tester, tester.getCenter(find.text("Outro").first));
    final spots = await openSpots(tester, drag);
    await drag.moveTo(spots[1]);
    await drag.moveBy(const Offset(1, 0));
    await tester.pump(const Duration(milliseconds: 200));
    final shown = tester.widget<PlaceSpots>(find.byType(PlaceSpots));
    expect((shown.aim, shown.spots[1].does), (1, "Replace"));
    await drag.moveTo(spots[6]);
    await tester.pump(const Duration(milliseconds: 200));
    await drag.up();
    await panel.settle();

    expect(kept(panel), [null, "Intro", null, null, null, null, "Outro"]);
    expect(place(panel), intro.pageId.value);
    expect(find.byType(PlaceSpots), findsNothing);
  });

  testWidgets("a drag that leaves the row closes it and pins nothing", (
    tester,
  ) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    final drag = await grab(tester, tester.getCenter(find.text("Outro").first));
    await openSpots(tester, drag);
    await drag.moveTo(tester.getCenter(find.byType(ResourceSurface)));
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byType(PlaceSpots), findsNothing);
    await drag.up();
    await panel.settle();
    expect(kept(panel), isEmpty);
  });

  for (final (how, motion) in [("motion", true), ("reduced motion", false)]) {
    testWidgets("a deleted place gives its number back with $how", (
      tester,
    ) async {
      final panel = await open(tester, motion: motion);
      await go(panel, far.pageId);
      await pin(panel, LogicalKeyboardKey.digit1);
      await go(panel, intro.pageId);
      panel.world.requireRealm.remoteChange((edit) => edit.delete(far.pageId));
      await panel.settle();
      expect(kept(panel), ["Far away"]);

      await panel.press(LogicalKeyboardKey.digit1);
      expect(kept(panel), isEmpty);
      expect(find.byType(PlaceChip), findsNothing);
      expect(place(panel), intro.pageId.value);
    });
  }

  testWidgets("the board pins at any number and goes there", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await panel.press(LogicalKeyboardKey.keyB);
    expect(find.byType(PlaceBoard), findsOneWidget);
    await panel.press(LogicalKeyboardKey.arrowRight);
    await panel.press(LogicalKeyboardKey.enter);
    expect(kept(panel), [null, "Intro"]);

    await panel.press(LogicalKeyboardKey.escape);
    await go(panel, far.pageId);
    await panel.press(LogicalKeyboardKey.keyB);
    await panel.press(LogicalKeyboardKey.digit2);
    expect(find.byType(PlaceBoard), findsNothing);
    expect(place(panel), intro.pageId.value);
  });

  testWidgets("a place taken off the board is the page itself", (tester) async {
    final panel = await open(tester);
    await go(panel, outro.pageId);
    await pin(panel, LogicalKeyboardKey.digit2);
    await go(panel, far.pageId);
    await pin(panel, LogicalKeyboardKey.digit1);
    await go(panel, intro.pageId);
    await panel.press(LogicalKeyboardKey.keyB);
    Offset cell(String name) => tester.getCenter(
      find.descendant(of: find.byType(PlaceBoard), matching: find.text(name)),
    );

    // On the board it changes places.
    var drag = await grab(tester, cell("Outro"));
    await drag.moveTo(cell("Far away"));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await panel.settle();
    expect(kept(panel), ["Outro", "Far away"]);
    expect(find.byType(PlaceBoard), findsOneWidget);

    // Beside it, it goes into a chapter.
    drag = await grab(tester, cell("Outro"));
    final chapter = tester.getCenter(find.text("Act 1").first);
    await drag.moveTo(chapter);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(PlaceBoard).hitTestable(), findsNothing);
    expect(find.byType(ResourceDragFeedback), findsOneWidget);
    await drag.moveTo(chapter + const Offset(3, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await panel.settle();
    expect(find.byType(PlaceBoard), findsNothing);
    expect(kept(panel), ["Outro", "Far away"]);
    expect(
      panel.world.container
          .read(
            workingAuthoringDocumentProvider(panel.world.requireRealm.scope),
          )
          .requireValue
          .resource(outro.pageId)!
          .readAt(editorRootPath.field("chapter")),
      isA<PortablePathValue<skir.DataValue>>().having(
        (it) => it.value.authoredString,
        "chapter",
        "Act 1",
      ),
    );
    expect(panel.world.container.read(resourceInHandProvider), isNull);
  });

  testWidgets("a number rests while a person types", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await pin(panel, LogicalKeyboardKey.digit1);
    await go(panel, far.pageId);
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), far.pageId.value);
  });

  Future<PanelDriver> example(WidgetTester tester) => tester.pumpPanel([
    signedIn(ada, organization: acme),
    exampleRealm(),
    window(const Size(1600, 1000)),
  ]);
  skir.ResourceId exampleResource(String name) =>
      ExampleRealm.named.firstWhere((it) => it.$1.endsWith(name)).$2;
  final arrival = exampleResource(": Arrival at the quay");

  testWidgets("a canvas comes back as a person left it", (tester) async {
    final panel = await example(tester);
    await go(panel, arrival);
    final canvas = GraphDriver(tester);
    await canvas.pan(const Offset(-140, 60), from: const Offset(0, 150));
    await pin(panel, LogicalKeyboardKey.digit1);
    final left = canvas.rectOf("Welcome");

    await go(panel, exampleResource(": Wallet"));
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), arrival.value);
    expect(canvas.rectOf("Welcome"), rectMoreOrLessEquals(left, epsilon: 1));
  });

  testWidgets("what was selected is selected again", (tester) async {
    final panel = await example(tester);
    final welcome = exampleResource(": welcome");
    await go(panel, arrival);
    await tester.tapAt(GraphDriver(tester).rectOf("Welcome").center);
    await panel.settle();
    await pin(panel, LogicalKeyboardKey.digit1);
    expect(kept(panel), ["Welcome"]);

    await go(panel, exampleResource(": Wallet"));
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), arrival.value);
    expect(panel.world.container.read(selectionProvider).map((it) => it.id), [
      welcome.value,
    ]);
  });

  testWidgets("a card dragged from its canvas is pinned and stays there", (
    tester,
  ) async {
    final panel = await example(tester);
    await go(panel, exampleTagsId);
    final before = GraphDriver(tester).rectOf("Quest");

    final drag = await grab(tester, before.center);
    final spots = await openSpots(tester, drag);
    await drag.moveTo(spots[4]);
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await panel.settle();

    expect(kept(panel), [null, null, null, null, "Quest"]);
    expect(
      GraphDriver(tester).rectOf("Quest"),
      rectMoreOrLessEquals(before, epsilon: 0.5),
    );
    expect(panel.world.requireRealm.saves, isEmpty);
  });

  testWidgets("held still over a place, it opens and the drag goes on there", (
    tester,
  ) async {
    final panel = await example(tester);
    await go(panel, arrival);
    await pin(panel, LogicalKeyboardKey.digit4);
    await go(panel, exampleTagsId);
    final drag = await grab(tester, GraphDriver(tester).rectOf("Quest").center);
    final spots = await openSpots(tester, drag);
    await drag.moveTo(spots[3]);
    await drag.moveBy(const Offset(1, 0));
    await tester.pump(HeldStill.rests - const Duration(milliseconds: 50));
    expect(place(panel), exampleTagsId.value);
    for (var frame = 0; frame < 120; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(place(panel), arrival.value);

    // The row stays open under the pointer until it goes to the page.
    expect(find.byType(PlaceSpots), findsOneWidget);
    expect(find.byType(LiftedCard), findsOneWidget);
    await drag.moveTo(tester.getCenter(find.byType(Graph)));
    await drag.moveBy(const Offset(1, 0));
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byType(PlaceSpots), findsNothing);
    final held = panel.world.container.read(resourceInHandProvider)!;
    expect(held.canHover, isTrue);
    expect(
      held.pointer,
      tester.getCenter(find.byType(Graph)) + const Offset(1, 0),
    );
    await drag.up();
    await panel.settle();
    expect(panel.world.container.read(resourceInHandProvider), isNull);
    expect(find.byType(LiftedCard), findsNothing);
    expect(kept(panel), [null, null, null, "Arrival at the quay"]);
  });

  group("the card says what letting go does now:", () {
    Future<void> pass(WidgetTester tester, Duration time) async {
      const frame = Duration(milliseconds: 20);
      for (var passed = Duration.zero; passed < time; passed += frame) {
        await tester.pump(frame);
      }
    }

    String? says(WidgetTester tester) => tester
        .widgetList<DropHintChip>(find.byType(DropHintChip))
        .lastOrNull
        ?.hint;

    /// Takes "Quest" from its page, with "Arrival at the quay" pinned at 4.
    Future<(PanelDriver, TestGesture, List<Offset>)> take(
      WidgetTester tester,
    ) async {
      final panel = await example(tester);
      await go(panel, arrival);
      await pin(panel, LogicalKeyboardKey.digit4);
      await go(panel, exampleTagsId);
      final drag = await grab(
        tester,
        GraphDriver(tester).rectOf("Quest").center,
      );
      final spots = await openSpots(tester, drag);
      return (panel, drag, spots);
    }

    const soon = Duration(milliseconds: 200);
    final filling = HeldStill.rests + soon;

    testWidgets("at once it replaces, and undo brings the pin back", (
      tester,
    ) async {
      final (panel, drag, spots) = await take(tester);
      final semantics = tester.ensureSemantics();
      await drag.moveTo(spots[6]);
      await pass(tester, soon);
      expect(says(tester), "Pin here as 7");
      await drag.moveTo(spots[3]);
      await pass(tester, soon);
      expect(says(tester), startsWith("Replace pin 4"));
      expect(
        find.bySemanticsLabel(RegExp("Replace pin 4, Arrival at the quay")),
        findsOneWidget,
      );
      await drag.up();
      await panel.settle();
      expect(place(panel), exampleTagsId.value);
      expect(kept(panel), [null, null, null, "Quest"]);
      expect(panel.world.requireRealm.saves, isEmpty);
      await panel.pressPrimary(LogicalKeyboardKey.keyZ);
      expect(kept(panel), [null, null, null, "Arrival at the quay"]);
      semantics.dispose();
    });

    testWidgets("while the pin fills up it opens, and pins nothing", (
      tester,
    ) async {
      final (panel, drag, spots) = await take(tester);
      await drag.moveTo(spots[3]);
      await pass(tester, filling);
      expect(place(panel), exampleTagsId.value);
      expect(says(tester), "Open Arrival at the quay");
      await drag.up();
      await panel.settle();
      expect(place(panel), arrival.value);
      expect(kept(panel), [null, null, null, "Arrival at the quay"]);
      expect(panel.world.requireRealm.saves, isEmpty);
    });

    testWidgets("a hand that goes on stops the opening at once", (
      tester,
    ) async {
      final (panel, drag, spots) = await take(tester);
      await drag.moveTo(spots[3]);
      await pass(tester, filling);
      await drag.moveBy(const Offset(12, 0));
      await tester.pump();
      await tester.pump();
      expect(says(tester), startsWith("Replace pin 4"));
      await drag.up();
      await panel.settle();
      expect(place(panel), exampleTagsId.value);
      expect(kept(panel), [null, null, null, "Quest"]);
    });

    testWidgets("a hand that is late keeps the pin that just opened", (
      tester,
    ) async {
      final (panel, drag, spots) = await take(tester);
      await drag.moveTo(spots[3]);
      await pass(tester, const Duration(seconds: 2));
      expect(place(panel), arrival.value);
      expect(says(tester), "Arrival at the quay is open");
      await drag.moveBy(const Offset(1, 0));
      await pass(tester, soon);
      expect(says(tester), "Arrival at the quay is open");
      await drag.up();
      await panel.settle();
      expect(kept(panel), [null, null, null, "Arrival at the quay"]);
      expect(panel.world.requireRealm.saves, isEmpty);
    });

    testWidgets("a pin trades its number or moves", (tester) async {
      final panel = await open(tester);
      await go(panel, intro.pageId);
      await pin(panel, LogicalKeyboardKey.digit1);
      await go(panel, far.pageId);
      await pin(panel, LogicalKeyboardKey.digit2);
      final drag = await grab(
        tester,
        tester.getCenter(
          find.descendant(
            of: find.byType(PlaceChip),
            matching: find.text("Intro"),
          ),
        ),
      );
      final spots = await openSpots(tester, drag);
      await drag.moveTo(spots[0]);
      await pass(tester, soon);
      expect(says(tester), "Stays pin 1");
      await drag.moveTo(spots[4]);
      await pass(tester, soon);
      expect(says(tester), "Move to 5");
      await drag.moveTo(spots[1]);
      await pass(tester, const Duration(seconds: 2));
      expect(place(panel), far.pageId.value);
      expect(says(tester), startsWith("Swap with pin 2"));
      await drag.up();
      await panel.settle();
      expect(kept(panel), ["Far away", "Intro"]);
    });
  });

  testWidgets("the open row keeps its columns on a page with less room", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
      window(const Size(1300, 900)),
    ]);
    await go(panel, arrival);
    await tester.tapAt(GraphDriver(tester).rectOf("Welcome").center);
    await panel.settle();
    // The page comes back with the inspector of what is selected beside it.
    await pin(panel, LogicalKeyboardKey.digit4);
    await go(panel, exampleTagsId);
    panel.world.container.read(selectionProvider.notifier).selectAll(const []);
    await panel.settle();
    SpotsLayout layout() =>
        tester.widget<PlaceSpots>(find.byType(PlaceSpots)).layout;
    final drag = await grab(tester, GraphDriver(tester).rectOf("Quest").center);
    final spots = await openSpots(tester, drag);
    final before = layout();
    expect(before.columns, KeptPlaces.most);
    await drag.moveTo(spots[3]);
    await drag.moveBy(const Offset(1, 0));
    for (var frame = 0; frame < 120; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(place(panel), arrival.value);
    expect(layout().width, lessThan(before.width - 100));
    expect(layout().columns, KeptPlaces.most);
    await drag.cancel();
    await panel.settle();
  });

  testWidgets("a card carried in from the sidebar scrolls at the edge", (
    tester,
  ) async {
    final panel = await example(tester);
    await go(panel, arrival);
    final canvas = tester.getRect(find.byType(Graph));
    final before = GraphDriver(tester).rectOf("Welcome");
    final drag = await grab(
      tester,
      tester.getCenter(find.text("Wallet").first),
    );
    Future<void> hold(Offset at, int milliseconds) async {
      await drag.moveTo(at);
      for (var passed = 0; passed < milliseconds; passed += 20) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await hold(canvas.centerRight - const Offset(12, 0), 1000);
    expect(
      GraphDriver(tester).rectOf("Welcome").left,
      lessThan(before.left - 100),
    );
    // Taking it away again brings back what the person looked at.
    await hold(canvas.topCenter - const Offset(0, 80), 600);
    expect(
      GraphDriver(tester).rectOf("Welcome"),
      rectMoreOrLessEquals(before, epsilon: 0.5),
    );
    await drag.up();
    await panel.settle();
  });

  testWidgets("the keyboard reaches the path below the page", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    final step = find.descendant(
      of: find.byType(PlacePath),
      matching: find.text("Route"),
    );
    bool there() {
      final focus = FocusManager.instance.primaryFocus?.context;
      return focus != null &&
          focus.findAncestorWidgetOfExactType<PlacePath>() != null &&
          find
              .descendant(
                of: find.byElementPredicate((it) => it == focus),
                matching: step,
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var tab = 0; tab < 60 && !there(); tab++) {
      await panel.press(LogicalKeyboardKey.tab);
    }
    expect(there(), isTrue);
    await panel.press(LogicalKeyboardKey.enter);
    expect(place(panel), route.bookId.value);
  });

  group("nine places with long names", () {
    Future<PanelDriver> full(WidgetTester tester) async {
      final panel = await open(tester, size: const Size(900, 800));
      await go(panel, intro.pageId);
      final places = panel.world.container.read(
        keptPlacesProvider(panel.world.requireRealm.scope).notifier,
      );
      for (var index = 0; index < KeptPlaces.most; index++) {
        final page = [intro, outro, far].elementAtOrNull(index);
        places.keep(
          KeptPlace(
            place: RealmPlace(
              open: page?.pageId ?? skir.ResourceId(value: "gone:$index"),
            ),
            name: "A place with a long name $index",
          ),
          KeptPlaces.most - 1 - index,
        );
      }
      await panel.settle();
      return panel;
    }

    Rect chip(WidgetTester tester, int index) =>
        tester.getRect(find.byType(PlaceChip).at(index));

    testWidgets("leave the pin in view and keep their width", (tester) async {
      await full(tester);
      expect(find.byIcon(Icons.push_pin_rounded).hitTestable(), findsOneWidget);
      expect(chip(tester, 0).width, greaterThan(150));
    });

    testWidgets("bring the open one into view", (tester) async {
      final panel = await full(tester);
      final row = tester.getRect(find.byType(PlaceRail));
      expect(chip(tester, 8).right, lessThanOrEqualTo(row.right));
      await go(panel, far.pageId);
      expect(chip(tester, 6).left, greaterThanOrEqualTo(row.left));
    });

    testWidgets("move with the wheel and the right mouse button", (
      tester,
    ) async {
      final panel = await full(tester);
      final row = tester.getRect(find.byType(PlaceRail));
      final at = row.centerLeft + const Offset(80, 0);
      final started = chip(tester, 4).left;

      final wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(at);
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
      await panel.settle();
      expect(chip(tester, 4).left, closeTo(started + 120, 1));

      final drag = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      for (var step = 0; step < 5; step++) {
        await drag.moveBy(const Offset(20, 0));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await drag.up();
      await panel.settle();
      expect(chip(tester, 4).left, greaterThan(started + 180));
      expect(find.text("Unpin"), findsNothing);
      expect(kept(panel), hasLength(KeptPlaces.most));
    });
  });
}
