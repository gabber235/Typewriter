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
  }) => tester.pumpPanel([
    signedIn(ada, organization: acme),
    realm(books: [route, other], pages: [intro, outro, far]),
    window(size),
  ]);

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
    expect((shown.aim, shown.spots[1].does), (1, "Replaces"));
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

  testWidgets("a deleted place gives its number back", (tester) async {
    final panel = await open(tester);
    await go(panel, far.pageId);
    await pin(panel, LogicalKeyboardKey.digit1);
    await go(panel, intro.pageId);
    panel.world.requireRealm.remoteChange((edit) => edit.delete(far.pageId));
    await panel.settle();
    expect(kept(panel), ["Far away"]);

    await panel.press(LogicalKeyboardKey.digit1);
    expect(kept(panel), isEmpty);
    expect(place(panel), intro.pageId.value);
  });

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
