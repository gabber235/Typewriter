import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Where on the card a person takes it, near its start.
const _grip = Offset(30, 10);

/// What a person has in their hand while pages open, scroll and close under it.
void main() {
  skir.ResourceId named(String name) =>
      ExampleRealm.named.firstWhere((it) => it.$1.endsWith(name)).$2;
  final arrival = named(": Arrival at the quay");
  final request = named(": The keeper's request");
  final welcome = named(": welcome");

  Future<PanelDriver> open(WidgetTester tester, skir.ResourceId page) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface(page);
    await panel.settle();
    return panel;
  }

  // The page is shown smaller to fit, so a place on it is rarely a whole pixel.
  Matcher about(Rect place) => rectMoreOrLessEquals(place, epsilon: 0.01);

  Future<void> pass(WidgetTester tester, int milliseconds) async {
    for (var passed = 0; passed < milliseconds; passed += 20) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<TestGesture> grab(WidgetTester tester, Offset at) async {
    final drag = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(25, 0));
    await pass(tester, 60);
    return drag;
  }

  String? place(PanelDriver panel) => panel.world.container
      .read(routedResourceProvider(panel.world.requireRealm.scope))
      ?.value;

  Finder inTree(String name) => find.descendant(
    of: find.byType(ResourceTree),
    matching: find.text(name, findRichText: true),
  );

  /// Where [id] stands on its canvas, as the document has it.
  GraphGridRect standsAt(PanelDriver panel, skir.ResourceId id) =>
      panel.working.resource(id)!.graphRect(panel.working.catalog)!;

  /// Takes the card "Welcome" along to another page, which is kept at
  /// 1, and tells where the card was.
  Future<(PanelDriver, TestGesture, Rect)> carry(WidgetTester tester) async {
    final panel = await open(tester, request);
    await panel.graph.shiftPress(LogicalKeyboardKey.digit1);
    await panel.openSurface(arrival);
    await panel.settle();
    final before = GraphDriver(tester).rectOf("Welcome");
    final drag = await grab(tester, before.topLeft + _grip);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await pass(tester, 1200);
    return (panel, drag, before);
  }

  testWidgets("a number opens a place under what is held, which stays the same "
      "card", (tester) async {
    final (panel, drag, before) = await carry(tester);
    expect(place(panel), request.value);
    expect(find.byType(ResourceDragFeedback), findsNothing);

    Future<Rect> looksTheSame(Offset at) async {
      await drag.moveTo(at);
      await pass(tester, 400);
      final now = tester.getRect(find.byType(LiftedCard));
      expect(now, about(now.topLeft & before.size));
      expect(
        find.descendant(
          of: find.byType(LiftedCard),
          matching: find.text("Welcome"),
        ),
        findsOneWidget,
      );
      return now;
    }

    final canvas = tester.getCenter(find.byType(Graph));
    expect(await looksTheSame(canvas), about((canvas - _grip) & before.size));
    final name = tester.getCenter(inTree("The keeper's request"));
    final beside = await looksTheSame(name);
    final tree = tester.getRect(find.byType(ResourceTree));
    expect(beside.left, greaterThan(tree.right));
    expect(beside.top, moreOrLessEquals(name.dy - _grip.dy, epsilon: 0.01));
    final pins = tester.getCenter(find.byType(PlaceTray));
    final under = await looksTheSame(pins);
    expect(
      under.top,
      greaterThan(tester.getRect(find.byType(PlaceSpots)).bottom),
    );
    expect(under.left, moreOrLessEquals(pins.dx - _grip.dx, epsilon: 0.01));
    expect(await looksTheSame(canvas), about((canvas - _grip) & before.size));
    await drag.cancel();
    await panel.settle();
  });

  testWidgets("the card glides off the names and tells what letting go does", (
    tester,
  ) async {
    final panel = await open(tester, arrival);
    final from = GraphDriver(tester).rectOf("Welcome");
    final drag = await grab(tester, from.topLeft + _grip);
    final tree = tester.getRect(find.byType(ResourceTree));
    final name = tester.getRect(inTree("The keeper's request"));
    Rect card() => tester.getRect(find.byType(LiftedCard));
    await drag.moveTo(name.center);
    await tester.pump();
    await tester.pump();
    var before = card();
    expect(
      before.topLeft,
      offsetMoreOrLessEquals(name.center - _grip, epsilon: 0.01),
    );
    for (var passed = 0; passed < 400; passed += 10) {
      await tester.pump(const Duration(milliseconds: 10));
      final now = card();
      expect(now.left, greaterThanOrEqualTo(before.left));
      expect(now.left - before.left, lessThan(60));
      before = now;
    }
    expect(before.left, greaterThan(tree.right));
    final hint = tester.getRect(find.byType(DropHintChip));
    expect(hint.overlaps(tree), isFalse);
    expect(hint.top, greaterThan(before.bottom));
    expect(tester.getRect(inTree("The keeper's request")), name);
    await drag.cancel();
    await panel.settle();
  });

  testWidgets("the card glides back from the names to its own canvas", (
    tester,
  ) async {
    final panel = await open(tester, arrival);
    final from = GraphDriver(tester).rectOf("Welcome");
    final drag = await grab(tester, from.topLeft + _grip);
    final tree = tester.getRect(find.byType(ResourceTree));
    await drag.moveTo(tree.center);
    await pass(tester, 400);
    var before = tester.getRect(find.byType(LiftedCard));
    final canvas = Offset(tree.right + 60, tree.center.dy);
    await drag.moveTo(canvas);
    final home = canvas - _grip;
    for (var passed = 0; passed < 400; passed += 10) {
      await tester.pump(const Duration(milliseconds: 10));
      if (find.byType(LiftedCard).evaluate().isEmpty) break;
      before = tester.getRect(find.byType(LiftedCard));
    }
    expect(find.byType(LiftedCard), findsNothing);
    expect(before.topLeft, offsetMoreOrLessEquals(home, epsilon: 8));
    await drag.cancel();
    await panel.settle();
  });

  testWidgets("without motion the card is beside the names at once", (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final (panel, drag, _) = await carry(tester);
    await drag.moveTo(tester.getCenter(inTree("Arrival at the quay")));
    await tester.pump();
    await tester.pump();
    expect(
      tester.getRect(find.byType(LiftedCard)).left,
      greaterThan(tester.getRect(find.byType(ResourceTree)).right),
    );
    await drag.cancel();
    await panel.settle();
  });

  testWidgets("a card from another page lands exactly where its place shows", (
    tester,
  ) async {
    final (panel, drag, _) = await carry(tester);
    Map<GraphIdentifier, Rect> shown() =>
        tester.widget<GraphSurface>(find.byType(GraphSurface)).hold.value.slots;
    final canvas = tester.getRect(find.byType(Graph));
    await drag.moveTo(canvas.center + const Offset(37, 141));
    await pass(tester, 200);
    final slot = shown().values.single;
    await drag.moveBy(const Offset(120, 0));
    await pass(tester, 200);
    final next = shown().values.single;
    expect(next.left, greaterThan(slot.left));

    await drag.up();
    await panel.settle();
    expect(panel.working.relations.ownedBy(request), contains(welcome));
    final cell = tester.widget<GraphSurface>(find.byType(GraphSurface));
    final landed = standsAt(panel, welcome);
    final size = next.width / landed.width;
    expect(cell.hold.value.slots, isEmpty);
    expect(
      Offset(landed.x * size, landed.y * size),
      offsetMoreOrLessEquals(next.topLeft, epsilon: 0.01),
    );
  });

  testWidgets("let go while it still glides back, it lands from there", (
    tester,
  ) async {
    final (panel, drag, _) = await carry(tester);
    final tree = tester.getRect(find.byType(ResourceTree));
    await drag.moveTo(tree.center);
    await pass(tester, 400);
    final canvas = tester.getRect(find.byType(Graph));
    await drag.moveTo(Offset(canvas.left + 300, canvas.center.dy + 140));
    await pass(tester, 40);
    final hand = tester.getRect(find.byType(LiftedCard));
    final home = Offset(canvas.left + 300, canvas.center.dy + 140) - _grip;
    expect((hand.topLeft - home).distance, greaterThan(30));

    await drag.up();
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 5));
      if (find.byType(LiftedCard).evaluate().isEmpty &&
          GraphDriver(tester).hasNode("Welcome")) {
        break;
      }
    }
    final first = GraphDriver(tester).rectOf("Welcome");
    expect(first.topLeft, offsetMoreOrLessEquals(hand.topLeft, epsilon: 12));
    await panel.settle();
  });

  testWidgets("dropped on the name of a page it waits there in the middle, "
      "selected", (tester) async {
    final panel = await open(tester, arrival);
    final drag = await grab(
      tester,
      GraphDriver(tester).rectOf("Welcome").center,
    );
    await drag.moveTo(tester.getCenter(inTree("The keeper's request")));
    await pass(tester, 300);
    await drag.moveBy(const Offset(1, 0));
    await pass(tester, 60);
    await drag.up();
    await panel.settle();
    expect(place(panel), arrival.value);
    expect(panel.working.relations.ownedBy(request), contains(welcome));
    final landed = standsAt(panel, welcome);
    for (final other in panel.working.relations.ownedBy(request)) {
      if (other == welcome) continue;
      expect(landed.overlaps(standsAt(panel, other)), isFalse);
    }

    await panel.openSurface(request);
    await panel.settle();
    expect(panel.world.container.read(selectionProvider).map((it) => it.id), [
      welcome.value,
    ]);
    expect(
      (GraphDriver(tester).rectOf("Welcome").center -
              tester.getCenter(find.byType(Graph)))
          .distance,
      lessThan(40),
    );
  });

  testWidgets("several leave their shapes behind, and keep how they stand to "
      "each other", (tester) async {
    final panel = await open(tester, arrival);
    final weather = named(": weather");
    final apart = (
      standsAt(panel, weather).x - standsAt(panel, welcome).x,
      standsAt(panel, weather).y - standsAt(panel, welcome).y,
    );
    final scope = panel.world.requireRealm.scope;
    panel.world.container.read(selectionProvider.notifier).selectAll([
      for (final id in [welcome, weather])
        AuthoringResourceIdentifier.inScope(scope, id),
    ]);
    await panel.settle();
    final drag = await grab(
      tester,
      GraphDriver(tester).rectOf("Weather").topLeft + _grip,
    );
    await drag.moveTo(tester.getCenter(inTree("The keeper's request")));
    await pass(tester, 300);
    expect(
      tester
          .widgetList<ShapeLeftBehind>(find.byType(ShapeLeftBehind))
          .where((it) => it.gone),
      hasLength(2),
    );
    expect(find.byType(LiftedCard), findsOneWidget);
    await drag.up();
    await panel.settle();
    final landed = (standsAt(panel, weather), standsAt(panel, welcome));
    expect((landed.$1.x - landed.$2.x, landed.$1.y - landed.$2.y), apart);
  });

  testWidgets("back on its own page the card is itself again", (tester) async {
    final (panel, drag, before) = await carry(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await pass(tester, 1200);
    expect(place(panel), arrival.value);
    final was = standsAt(panel, welcome);
    // Above it the canvas is empty. Below it lies a note, which takes drops.
    await drag.moveTo(before.topLeft + _grip - const Offset(0, 200));
    await pass(tester, 100);
    expect(find.byType(LiftedCard), findsNothing);
    await drag.up();
    await panel.settle();
    final now = standsAt(panel, welcome);
    expect((now.x - was.x, now.y - was.y), (0, -4));
  });

  testWidgets(
    "a page dragged further than its own line lives lands at the end",
    (tester) async {
      final atlas = book("Atlas");
      final pages = [
        for (var index = 0; index < 300; index++)
          Page(
            pageId: skir.ResourceId(value: "page:$index"),
            name: "Scene $index",
            chapter: "",
            bookId: atlas.bookId,
          ),
      ];
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(books: [atlas], pages: pages),
        window(const Size(1600, 1000)),
      ]);
      await panel.openSurface(pages.first.pageId);
      await panel.settle();
      final tree = tester.getRect(find.byType(ResourceTree));
      final drag = await tester.startGesture(
        tester.getCenter(inTree("Scene 1")),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(0, 12));
      await pass(tester, 60);
      final hand = Offset(tree.center.dx, tree.center.dy);
      await drag.moveTo(hand);
      final wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(hand);
      for (var turn = 0; turn < 30; turn++) {
        await tester.sendEventToBinding(wheel.scroll(const Offset(0, 600)));
        await pass(tester, 40);
      }
      expect(inTree("Scene 299"), findsOneWidget);
      expect(find.byType(ResourceDragFeedback), findsOneWidget);

      await drag.moveTo(
        tester.getCenter(inTree("Scene 290")) + const Offset(0, 9),
      );
      await pass(tester, 60);
      await drag.moveBy(const Offset(0, 1));
      await pass(tester, 60);
      await drag.up();
      await panel.settle();
      expect(find.byType(ResourceDragFeedback), findsNothing);
      final document = panel.working;
      final names = [
        for (final line in ResourceOutline.of(
          document,
          OutlineShape.of(document, atlas.bookId)!,
        ).lines((_) => true))
          line.name,
      ];
      expect(names.indexOf("Scene 1"), names.indexOf("Scene 290") + 1);
    },
  );
}
