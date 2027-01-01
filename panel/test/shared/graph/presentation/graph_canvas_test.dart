import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<PanelDriver> pumpCanvas(
    WidgetTester tester,
    List<GraphElement> elements, {
    List<GraphEdge> edges = const [],
    GraphMoveCommit? onMoved,
    GraphLinking? linking,
  }) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 800,
          height: 600,
          child: Graph(
            data: GraphData(cellSize: 50, elements: elements, edges: edges),
            onElementsMoved: onMoved,
            linking: linking,
            selectableFor: (id) => GraphSelectableIdentifier(id: id.id),
          ),
        ),
      ),
    );
    await panel.settle();
    return panel;
  }

  GraphEdge line(String from, String to) => GraphEdge(
    id: "$from to $to",
    source: GraphIdentifier(from),
    target: GraphIdentifier(to),
    color: Colors.grey,
  );

  testWidgets("the wheel zooms, and what is under the pointer stays there", (
    tester,
  ) async {
    final panel = await pumpCanvas(tester, [
      graphNode("a"),
      graphNode("b", x: 6, y: 4),
    ]);
    final before = panel.graph.rectOf("b");

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: before.center,
        scrollDelta: const Offset(0, -120),
      ),
    );
    await panel.settle();

    final after = panel.graph.rectOf("b");
    expect(after.width, greaterThan(before.width * 1.2));
    expect(after.center, offsetMoreOrLessEquals(before.center, epsilon: 0.5));
  });

  testWidgets("far away a graph turns into shapes, and never stops halfway", (
    tester,
  ) async {
    final panel = await tester.pumpFocusedNode("a", motion: true);
    double detail() => tester
        .renderObject<RenderGraphSurface>(find.byType(GraphSurface))
        .detail;
    expect(detail(), 1);

    for (var i = 0; i < 4; i++) {
      await panel.press(LogicalKeyboardKey.minus);
    }
    expect(detail(), 0);

    for (var i = 0; i < 4; i++) {
      await panel.press(LogicalKeyboardKey.equal);
    }
    expect(detail(), 1);
  });

  testWidgets("the card under the pointer has its whole name from afar", (
    tester,
  ) async {
    final panel = await pumpCanvas(tester, [
      graphNode("a"),
      graphNode("b", x: 6, y: 4),
    ]);
    GraphIdentifier? pointed() => tester
        .renderObject<RenderGraphSurface>(find.byType(GraphSurface))
        .marks
        .pointed;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(panel.graph.rectOf("b").center);
    await panel.settle();
    expect(pointed(), const GraphIdentifier("b"));

    await mouse.moveTo(Offset.zero);
    await panel.settle();
    expect(pointed(), isNull);
  });

  testWidgets("two fingers on a trackpad move the view", (tester) async {
    final panel = await pumpCanvas(tester, [graphNode("a")]);
    final before = panel.graph.rectOf("a");

    final fingers = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await fingers.panZoomStart(panel.graph.center);
    for (var step = 1; step <= 10; step++) {
      await fingers.panZoomUpdate(
        panel.graph.center,
        pan: Offset(-6.0 * step, 4.0 * step),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await fingers.panZoomEnd();
    await panel.settle();

    final moved = panel.graph.rectOf("a").topLeft - before.topLeft;
    expect(moved.dx, lessThan(-40));
    expect(moved.dy, greaterThan(20));
    expect(panel.graph.rectOf("a").size, before.size);
  });

  Set<String> selected(PanelDriver panel) => {
    for (final it in panel.container.read(selectionProvider)) it.id,
  };

  Future<void> dragMouse(
    WidgetTester tester,
    Offset from,
    Offset to, {
    int buttons = kPrimaryButton,
  }) async {
    final hand = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    );
    await hand.addPointer(location: Offset.zero);
    await hand.moveTo(from);
    await tester.pump();
    await hand.down(from);
    for (var step = 1; step <= 6; step++) {
      await hand.moveTo(Offset.lerp(from, to, step / 6)!);
      await tester.pump();
    }
    await hand.up();
    await hand.removePointer();
    await tester.pumpAndSettle();
  }

  testWidgets("dragging the ground with the mouse selects what the box touches "
      "and leaves the view where it is", (tester) async {
    final panel = await pumpCanvas(tester, [
      graphNode("a"),
      graphNode("b", x: 4),
      graphNode("c", x: 4, y: 6),
    ]);
    panel.container
        .read(selectionProvider.notifier)
        .select(GraphSelectableIdentifier(id: "c"));
    final before = panel.graph.rectOf("a");

    await dragMouse(
      tester,
      before.topLeft - const Offset(20, 20),
      panel.graph.rectOf("b").center,
    );

    expect(selected(panel), {"a", "b"});
    expect(panel.graph.rectOf("a"), before);
  });

  testWidgets("with shift held the box adds to the selection, and an empty box "
      "without it puts the selection away", (tester) async {
    final panel = await pumpCanvas(tester, [
      graphNode("a"),
      graphNode("b", x: 4),
      graphNode("c", x: 4, y: 6),
    ]);
    panel.container
        .read(selectionProvider.notifier)
        .select(GraphSelectableIdentifier(id: "c"));
    final outside = panel.graph.rectOf("a").topLeft - const Offset(20, 20);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await dragMouse(tester, outside, panel.graph.rectOf("b").center);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(selected(panel), {"a", "b", "c"});

    await dragMouse(tester, outside, outside - const Offset(40, 40));
    expect(selected(panel), isEmpty);
  });

  for (final (name, buttons) in const [
    ("right", kSecondaryButton),
    ("middle", kMiddleMouseButton),
  ]) {
    testWidgets("dragging with the $name button moves the view, also from a "
        "card", (tester) async {
      var menus = 0;
      final panel = await pumpCanvas(tester, [
        graphNode(
          "a",
          body: GestureDetector(
            onSecondaryTap: () => menus++,
            child: GraphNode("a"),
          ),
        ),
        graphNode("b", x: 4),
      ]);
      final before = panel.graph.rectOf("a");

      await dragMouse(
        tester,
        before.center,
        before.center + const Offset(60, 30),
        buttons: buttons,
      );

      final moved = panel.graph.rectOf("a").topLeft - before.topLeft;
      expect(moved.dx, greaterThanOrEqualTo(60));
      expect(moved.dy, greaterThanOrEqualTo(30));
      expect(selected(panel), isEmpty);
      expect(menus, 0);
    });
  }

  testWidgets("a right click that stays in place is for the card", (
    tester,
  ) async {
    var menus = 0;
    final panel = await pumpCanvas(tester, [
      graphNode(
        "a",
        body: GestureDetector(
          onSecondaryTap: () => menus++,
          child: GraphNode("a"),
        ),
      ),
    ]);
    final before = panel.graph.rectOf("a");

    await tester.tapAt(
      before.center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await panel.settle();

    expect(menus, 1);
    expect(panel.graph.rectOf("a"), before);
  });

  testWidgets("with space held a drag moves the view, also from a card", (
    tester,
  ) async {
    final panel = await pumpCanvas(tester, [
      graphNode("a", body: const DraggableGraphNode("a")),
      graphNode("b", x: 4),
    ], onMoved: (_) => fail("The card moved"));
    final before = panel.graph.rectOf("a");

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await dragMouse(tester, before.center, before.center + const Offset(60, 0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);

    final moved = panel.graph.rectOf("a").left - before.left;
    expect(moved, greaterThanOrEqualTo(60));
    expect(selected(panel), isEmpty);
  });

  testWidgets("one finger moves the view", (tester) async {
    final panel = await pumpCanvas(tester, [graphNode("a")]);
    final before = panel.graph.rectOf("a");

    await panel.graph.pan(const Offset(-60, 0), from: const Offset(0, 150));
    await panel.settle();

    expect(panel.graph.rectOf("a").left, lessThan(before.left - 30));
    expect(selected(panel), isEmpty);
  });

  testWidgets("a finger that rests during a pinch presses nothing", (
    tester,
  ) async {
    final panel = await pumpCanvas(tester, [graphNode("a")]);
    final middle = panel.graph.center + const Offset(0, 150);
    final rests = await tester.startGesture(middle, pointer: 71);
    final moves = await tester.startGesture(
      middle + const Offset(200, 0),
      pointer: 72,
    );
    for (var step = 0; step < 10; step++) {
      await moves.moveBy(const Offset(-12, 0));
      await tester.pump();
    }
    await moves.up();
    final left = panel.graph.rectOf("a");
    await rests.moveBy(const Offset(1, 0));
    await rests.up();
    await panel.settle();

    expect(panel.graph.rectOf("a"), rectMoreOrLessEquals(left, epsilon: 2));
  });

  testWidgets("a card dropped on another one lands next to it", (tester) async {
    final moves = <GraphMoveCommitPayload>[];
    final panel = await pumpCanvas(tester, [
      graphNode("Held", body: const DraggableGraphNode("Held")),
      graphNode("There", x: 5),
    ], onMoved: moves.addAll);

    await panel.graph.drag("Held", const Offset(250, 0));

    final landed = moves.single;
    expect(landed.id.id, "Held");
    final place = Rect.fromLTWH(landed.x.toDouble(), landed.y.toDouble(), 2, 2);
    expect(place.overlaps(const Rect.fromLTWH(5, 0, 2, 2)), isFalse);
    expect((place.center - const Offset(6, 1)).distance, lessThanOrEqualTo(3));
  });

  testWidgets("tidying up moves everything in one change", (tester) async {
    final commits = <List<GraphMoveCommitPayload>>[];
    final panel = await pumpCanvas(
      tester,
      [
        graphNode("a", y: 9),
        graphNode("b", x: 1, y: 4),
        graphNode("c", x: 9, y: 1),
      ],
      edges: [line("a", "b"), line("b", "c")],
      onMoved: commits.add,
    );

    await panel.tapOn(find.bySemanticsLabel("Tidy up"));

    expect(commits, hasLength(1));
    final at = {for (final it in commits.single) it.id.id: (it.x, it.y)};
    expect({for (final place in at.values) place.$2}, hasLength(1));
  });

  group("a selected card", () {
    late ValueNotifier<double> height;

    Rect room(WidgetTester tester) => tester.getRect(find.byType(Graph));

    Future<PanelDriver> pumpRoom(
      WidgetTester tester,
      List<GraphElement> elements, {
      bool motion = false,
    }) async {
      height = ValueNotifier(600);
      addTearDown(height.dispose);
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ValueListenableBuilder(
            valueListenable: height,
            builder: (context, height, _) => SizedBox(
              width: 800,
              height: height,
              child: Graph(
                data: GraphData(
                  cellSize: 50,
                  elements: elements,
                  edges: const [],
                ),
                selectableFor: (id) => GraphSelectableIdentifier(id: id.id),
              ),
            ),
          ),
        ),
        motion: motion,
      );
      await panel.settle();
      return panel;
    }

    Future<void> select(PanelDriver panel, String id) async {
      panel.container.read(selectionProvider.notifier).selectAll([
        GraphSelectableIdentifier(id: id),
      ]);
      await panel.settle();
    }

    for (final (side, corner) in const [
      ("left", Offset(-30, 200)),
      ("top", Offset(300, -20)),
      ("right", Offset(770, 200)),
      ("bottom", Offset(300, 580)),
    ]) {
      testWidgets("that sticks out at the $side comes in, and no further", (
        tester,
      ) async {
        final panel = await pumpRoom(tester, [graphNode("a")]);
        await panel.graph.bring("a", corner);
        final before = panel.graph.rectOf("a");
        final seen = before.intersect(room(tester));

        await select(panel, "a");

        final after = panel.graph.rectOf("a");
        expect(room(tester).expandToInclude(after), room(tester));
        final moved = after.topLeft - before.topLeft;
        final hidden = Offset(
          before.width - seen.width,
          before.height - seen.height,
        );
        // It keeps some air to the edge.
        expect(moved.dx.abs(), lessThanOrEqualTo(hidden.dx + 24.5));
        expect(moved.dy.abs(), lessThanOrEqualTo(hidden.dy + 24.5));
        expect(
          hidden.dx == 0 ? moved.dx : moved.dy,
          moreOrLessEquals(0, epsilon: 0.5),
        );
      });
    }

    testWidgets("that shows wholly stays, also close to the edge", (
      tester,
    ) async {
      final panel = await pumpRoom(tester, [graphNode("a")]);
      await panel.graph.bring("a", const Offset(4, 4));
      final before = panel.graph.rectOf("a");

      await select(panel, "a");

      expect(panel.graph.rectOf("a"), before);
    });

    testWidgets("comes along when the room gets smaller, until a person moves "
        "the canvas", (tester) async {
      final panel = await pumpRoom(tester, [graphNode("a")]);
      await panel.graph.bring("a", const Offset(300, 500));
      await select(panel, "a");

      height.value = 400;
      await panel.settle();
      expect(
        room(tester).expandToInclude(panel.graph.rectOf("a")),
        room(tester),
      );

      await panel.graph.bring("a", const Offset(300, 380));
      final left = panel.graph.rectOf("a");
      height.value = 380;
      await panel.settle();
      expect(
        panel.graph.rectOf("a").center,
        offsetMoreOrLessEquals(left.center, epsilon: 1),
      );
    });

    testWidgets("never pulls the canvas away under a finger, also one that "
        "rests", (tester) async {
      final panel = await pumpRoom(tester, [
        graphNode("a"),
        graphNode("b", x: 6, y: 4),
      ], motion: true);
      await panel.graph.bring("a", const Offset(-30, 200));
      final finger = await tester.startGesture(
        room(tester).topLeft + const Offset(400, 60),
      );
      await finger.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 16));
      final resting = panel.graph.rectOf("a");
      expect(resting.left, lessThan(room(tester).left));

      await select(panel, "a");
      expect(panel.graph.rectOf("a"), resting);

      await finger.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        panel.graph.rectOf("a").topLeft,
        offsetMoreOrLessEquals(resting.topLeft + const Offset(0, 30)),
      );
      await finger.up();
      await panel.settle();

      // A finger that comes down stops what is still on its way.
      await select(panel, "b");
      await panel.graph.bring("a", const Offset(-30, 200));
      panel.container.read(selectionProvider.notifier).selectAll([
        GraphSelectableIdentifier(id: "a"),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final other = await tester.startGesture(
        room(tester).topLeft + const Offset(400, 60),
      );
      await tester.pump();
      final caught = panel.graph.rectOf("a");
      expect(caught.left, lessThan(room(tester).left));
      await panel.settle();
      expect(panel.graph.rectOf("a"), caught);
      await other.up();
      await panel.settle();
    });

    testWidgets("leaves the canvas to a hand on a trackpad, which presses "
        "nothing", (tester) async {
      final panel = await pumpRoom(tester, [graphNode("a")]);
      await panel.graph.bring("a", const Offset(-30, 200));
      final at = room(tester).topLeft + const Offset(400, 60);
      final hand = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await hand.panZoomStart(at);
      await hand.panZoomUpdate(at, pan: const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 16));
      final resting = panel.graph.rectOf("a");
      expect(resting.left, lessThan(room(tester).left));

      await select(panel, "a");
      expect(panel.graph.rectOf("a"), resting);

      await hand.panZoomEnd();
      await panel.settle();
      expect(selected(panel), {"a"});
    });

    testWidgets("that is larger than the room shows where its name is", (
      tester,
    ) async {
      final panel = await pumpRoom(tester, [
        graphElement("large", x: 0, y: 0, width: 40, height: 30),
      ]);
      await panel.graph.bring("large", const Offset(-900, -700));

      await select(panel, "large");

      final start = panel.graph.rectOf("large").topLeft - room(tester).topLeft;
      expect(start.dx, inInclusiveRange(0, 100));
      expect(start.dy, inInclusiveRange(0, 100));
    });

    testWidgets("that is an area in sight leaves the canvas where it is, also "
        "when the room gets smaller", (tester) async {
      final panel = await pumpRoom(tester, [
        graphElement("area", width: 40, height: 30, carries: true),
      ]);
      await panel.graph.bring("area", const Offset(-900, -700));
      Offset fromTheMiddle() =>
          panel.graph.rectOf("area").topLeft - room(tester).center;
      final before = fromTheMiddle();

      await select(panel, "area");
      expect(fromTheMiddle(), offsetMoreOrLessEquals(before, epsilon: 1));

      // Whatever is selected, the canvas keeps its middle.
      height.value = 400;
      await panel.settle();
      expect(fromTheMiddle(), offsetMoreOrLessEquals(before, epsilon: 1));
    });

    testWidgets("that is an area out of sight comes in", (tester) async {
      final panel = await pumpRoom(tester, [
        graphNode("a"),
        graphElement("area", x: 20, width: 40, height: 30, carries: true),
      ]);
      await select(panel, "a");
      expect(
        panel.graph.rectOf("a").left + 20 * 50,
        greaterThan(room(tester).right),
      );

      await select(panel, "area");

      final start = panel.graph.rectOf("area").topLeft - room(tester).topLeft;
      expect(start.dx, inInclusiveRange(0, 100));
      expect(start.dy, inInclusiveRange(0, 100));
    });
  });

  group("a new card is let go for good once a person moves the canvas,", () {
    // How far the card has to go to stick out of the graph, still in sight.
    double outOfView(WidgetTester tester, PanelDriver panel) =>
        tester.getRect(find.byType(Graph)).bottom -
        panel.graph.rectOf("new").bottom +
        20;
    final ways =
        <
          String,
          Future<void> Function(
            WidgetTester tester,
            PanelDriver panel,
            ValueNotifier<double> height,
          )
        >{
          "with a finger": (tester, panel, _) => tester.dragFrom(
            tester.getRect(find.byType(Graph)).topLeft + const Offset(300, 60),
            Offset(0, outOfView(tester, panel)),
          ),
          "with a finger while the room gets smaller":
              (tester, panel, height) async {
                final by = Offset(0, outOfView(tester, panel) / 10);
                final finger = await tester.startGesture(
                  tester.getRect(find.byType(Graph)).topLeft +
                      const Offset(300, 60),
                );
                for (var step = 0; step < 10; step++) {
                  if (step == 5) height.value = 560;
                  await finger.moveBy(by);
                  await tester.pump(const Duration(milliseconds: 16));
                }
                await finger.up();
              },
          "with two fingers": (tester, panel, _) =>
              panel.graph.pinch(spread: 80, step: 12, steps: 20),
          "with the wheel": (tester, panel, _) => tester.sendEventToBinding(
            PointerScrollEvent(
              position: tester.getCenter(find.byType(Graph)),
              scrollDelta: const Offset(0, -900),
            ),
          ),
        };
    for (final MapEntry(key: how, value: moves) in ways.entries) {
      testWidgets(how, (tester) async {
        final elements = ValueNotifier([graphNode("a")]);
        final height = ValueNotifier(600.0);
        addTearDown(elements.dispose);
        addTearDown(height.dispose);
        final panel = await tester.pumpPanel(
          const [],
          at: PanelLocation.component(
            ListenableBuilder(
              listenable: Listenable.merge([elements, height]),
              builder: (context, _) => SizedBox(
                width: 800,
                height: height.value,
                child: Graph(
                  data: GraphData(
                    cellSize: 50,
                    elements: elements.value,
                    edges: const [],
                  ),
                  selectableFor: (id) => GraphSelectableIdentifier(id: id.id),
                ),
              ),
            ),
          ),
        );
        await panel.settle();
        elements.value = [...elements.value, graphNode("new", x: 3, y: 4)];
        panel.container.read(selectionProvider.notifier).selectAll([
          GraphSelectableIdentifier(id: "new"),
        ]);
        await panel.settle();

        await moves(tester, panel, height);
        await panel.settle();
        final left = panel.graph.rectOf("new");
        final edge = tester.getRect(find.byType(Graph)).deflate(60);
        expect(
          edge.contains(left.topLeft) && edge.contains(left.bottomRight),
          isFalse,
          reason: "$left still lies where it would be brought back to",
        );

        // What opens below takes room, such as the sheet of the inspector. The
        // graph is in the middle of the window and keeps its own middle, so
        // nothing moves on the screen.
        height.value = 500;
        await panel.settle();

        final after = panel.graph.rectOf("new");
        expect(after.center, offsetMoreOrLessEquals(left.center, epsilon: 1));
      });
    }
  });

  testWidgets("a card that arrives while a finger moves the canvas leaves the "
      "canvas to the finger", (tester) async {
    final elements = ValueNotifier([graphNode("a")]);
    final height = ValueNotifier(600.0);
    addTearDown(elements.dispose);
    addTearDown(height.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ListenableBuilder(
          listenable: Listenable.merge([elements, height]),
          builder: (context, _) => SizedBox(
            width: 800,
            height: height.value,
            child: Graph(
              data: GraphData(
                cellSize: 50,
                elements: elements.value,
                edges: const [],
              ),
              selectableFor: (id) => GraphSelectableIdentifier(id: id.id),
            ),
          ),
        ),
      ),
      motion: true,
    );
    await panel.settle();
    final graph = tester.getRect(find.byType(Graph));
    var at = graph.topLeft + const Offset(300, 60);
    final finger = await tester.startGesture(at);
    Future<void> move(Offset by) async {
      at += by;
      await finger.moveBy(by);
      await tester.pump(const Duration(milliseconds: 16));
    }

    await move(const Offset(60, 0));
    await move(const Offset(6, 0));
    Offset grip() => panel.graph.rectOf("a").center - at;
    final held = grip();

    // It sticks out below, so it would be brought into view.
    final row = (graph.bottom - panel.graph.rectOf("a").top) ~/ 50;
    elements.value = [...elements.value, graphNode("new", y: row)];
    panel.container.read(selectionProvider.notifier).selectAll([
      GraphSelectableIdentifier(id: "new"),
    ]);
    await tester.pump();
    expect(
      panel.graph.rectOf("new").bottom,
      greaterThan(graph.bottom),
      reason: "it has to stick out for this test to say anything",
    );

    final slipped = <double>[];
    for (var step = 0; step < 20; step++) {
      await move(const Offset(6, 0));
      slipped.add((grip() - held).distance);
    }

    // What opens below takes room. The graph keeps its own middle in the middle
    // of the window, so nothing moves on the screen.
    height.value = 500;
    await panel.settle();
    slipped.add((grip() - held).distance);
    await finger.up();

    expect(
      slipped,
      everyElement(lessThan(1)),
      reason: "$slipped: each step of the finger, then the smaller room",
    );
  });

  group("lines", () {
    testWidgets("can only be drawn from a new card once it stands", (
      tester,
    ) async {
      final elements = ValueNotifier([graphNode("a")]);
      addTearDown(elements.dispose);
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          SizedBox(
            width: 800,
            height: 600,
            child: ValueListenableBuilder(
              valueListenable: elements,
              builder: (context, elements, _) => Graph(
                data: GraphData(
                  cellSize: 50,
                  elements: elements,
                  edges: const [],
                ),
                linking: _Linking(targets: const {}),
                selectableFor: (id) => GraphSelectableIdentifier(id: id.id),
              ),
            ),
          ),
        ),
        motion: true,
      );
      await panel.settle();

      final film = await tester.filmChange(() {
        elements.value = [
          ...elements.value,
          graphElement(
            "new",
            x: 3,
            y: 2,
            width: 2,
            height: 2,
            body: const GraphNode("new", color: Colors.black),
          ),
        ];
        panel.container.read(selectionProvider.notifier).selectAll([
          GraphSelectableIdentifier(id: "new"),
        ]);
      });

      final card = panel.graph.rectOf("new");
      final dot = tester
          .getRect(
            find.byWidgetPredicate(
              (it) =>
                  it is Semantics &&
                  (it.properties.label ?? "").startsWith("Drag to connect"),
            ),
          )
          .centerLeft
          .translate(9, 0);
      final between =
          (film.lightAt(0, dot) + film.lightAt(film.length - 1, dot)) / 2;
      final dotShows = [
        for (var frame = 0; frame < film.length; frame++)
          if (film.lightAt(frame, dot) < between) frame,
      ];
      // It is nearer until then, so it reaches past its place.
      final falls = [
        for (var frame = 0; frame < film.length; frame++)
          if (film.shows(frame, card.centerLeft - const Offset(2, 0))) frame,
      ];
      expect(falls, isNotEmpty);
      expect(dotShows, contains(film.length - 1));
      expect(dotShows.first, greaterThan(falls.last));
    });

    testWidgets("drawn to a card that takes them connect both", (tester) async {
      final linking = _Linking(targets: {"b"});
      final panel = await pumpCanvas(tester, [
        graphNode("a"),
        graphNode("b", x: 6),
      ], linking: linking);

      await _draw(tester, panel, to: panel.graph.rectOf("b").center);

      expect(linking.did, ["connect a to b"]);
    });

    testWidgets("drawn to a card that does not take them change nothing", (
      tester,
    ) async {
      final linking = _Linking(targets: {});
      final panel = await pumpCanvas(tester, [
        graphNode("a"),
        graphNode("b", x: 6),
      ], linking: linking);

      await _draw(tester, panel, to: panel.graph.rectOf("b").center);

      expect(linking.did, isEmpty);
    });

    testWidgets("drawn to the ground create what follows there", (
      tester,
    ) async {
      final linking = _Linking(targets: {"b"});
      final panel = await pumpCanvas(tester, [
        graphNode("a"),
        graphNode("b", x: 6),
      ], linking: linking);

      await _draw(
        tester,
        panel,
        to: panel.graph.rectOf("b").center + const Offset(0, 200),
      );

      expect(linking.did, ["create after a at 7, 5"]);
    });

    testWidgets("can still be drawn after zooming far out", (tester) async {
      final linking = _Linking(targets: {"b"});
      final panel = await pumpCanvas(tester, [
        graphNode("a"),
        graphNode("b", x: 6),
      ], linking: linking);
      final mouse = await _take(tester, panel);
      await mouse.moveBy(const Offset(40, 0));
      await tester.pump();

      for (var turn = 0; turn < 6; turn++) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: panel.graph.center,
            scrollDelta: const Offset(0, 160),
          ),
        );
        await panel.settle();
      }
      await mouse.moveTo(panel.graph.rectOf("b").center);
      await tester.pump();
      await mouse.up();
      await panel.settle();

      expect(linking.did, ["connect a to b"]);
    });

    testWidgets("end when the card they start at is deleted", (tester) async {
      final linking = _Linking(targets: {"b"});
      final elements = ValueNotifier([graphNode("a"), graphNode("b", x: 6)]);
      addTearDown(elements.dispose);
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          SizedBox(
            width: 800,
            height: 600,
            child: ValueListenableBuilder(
              valueListenable: elements,
              builder: (context, elements, _) => Graph(
                data: GraphData(
                  cellSize: 50,
                  elements: elements,
                  edges: const [],
                ),
                linking: linking,
                selectableFor: (id) => GraphSelectableIdentifier(id: id.id),
              ),
            ),
          ),
        ),
      );
      await panel.settle();
      GraphLinkDraft? draft() =>
          tester.widget<GraphLinkTools>(find.byType(GraphLinkTools)).draft;
      final mouse = await _take(tester, panel);
      await mouse.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(draft(), isNotNull);

      elements.value = [graphNode("b", x: 6)];
      await panel.settle();
      expect(draft(), isNull);

      await mouse.up();
      await panel.settle();
      expect(linking.did, isEmpty);
    });

    testWidgets("are cut with the tool that shows on them", (tester) async {
      final linking = _Linking(targets: {"b"});
      final panel = await pumpCanvas(
        tester,
        [graphNode("a"), graphNode("b", x: 6)],
        edges: [line("a", "b")],
        linking: linking,
      );
      await _between(tester, panel);

      await panel.tapOn(find.bySemanticsLabel("Cut this line"));

      expect(linking.did, ["cut a to b"]);
    });

    testWidgets("take something in between with the other tool", (
      tester,
    ) async {
      final linking = _Linking(targets: {"b"});
      final panel = await pumpCanvas(
        tester,
        [graphNode("a"), graphNode("b", x: 8)],
        edges: [line("a", "b")],
        linking: linking,
      );
      final mouse = await _between(tester, panel);

      await panel.tapOn(find.bySemanticsLabel("Add something in between"));
      await mouse.removePointer();

      expect(linking.did.single, startsWith("create after a"));
      expect(linking.did.single, endsWith("into a to b"));
    });

    testWidgets("lead somewhere else when their end is dragged there", (
      tester,
    ) async {
      final linking = _Linking(targets: {"b", "c"});
      final panel = await pumpCanvas(
        tester,
        [graphNode("a"), graphNode("b", x: 6), graphNode("c", x: 6, y: 4)],
        edges: [line("a", "b")],
        linking: linking,
      );
      final mouse = await _between(tester, panel);

      final from = tester.getCenter(
        find.byWidgetPredicate(
          (it) =>
              it is Semantics &&
              it.properties.label == "Drag to lead this line somewhere else",
        ),
      );
      final to = panel.graph.rectOf("c").center;
      await mouse.moveTo(from);
      await mouse.down(from);
      for (var step = 1; step <= 8; step++) {
        await mouse.moveTo(Offset.lerp(from, to, step / 8)!);
        await tester.pump();
      }
      await mouse.up();
      await panel.settle();

      expect(linking.did, ["reroute a to b to c"]);
    });
  });
}

/// Points at the middle of the line from the card "a" to "b".
Future<TestGesture> _between(WidgetTester tester, PanelDriver panel) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(
    Rect.fromPoints(
      panel.graph.rectOf("a").centerRight,
      panel.graph.rectOf("b").centerLeft,
    ).center,
  );
  await panel.settle();
  return mouse;
}

/// Draws a line from the outlet of the card "a" [to] a place on screen.
Future<void> _draw(
  WidgetTester tester,
  PanelDriver panel, {
  required Offset to,
}) async {
  final from = panel.graph.rectOf("a").center;
  final mouse = await _take(tester, panel);
  for (var step = 1; step <= 8; step++) {
    await mouse.moveTo(Offset.lerp(from, to, step / 8)!);
    await tester.pump();
  }
  await mouse.up();
  await panel.settle();
}

/// Presses the mouse on the outlet of the card "a".
Future<TestGesture> _take(WidgetTester tester, PanelDriver panel) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(panel.graph.rectOf("a").center);
  await panel.settle();
  final from = tester.getCenter(
    find.byWidgetPredicate(
      (it) =>
          it is Semantics &&
          (it.properties.label ?? "").startsWith("Drag to connect next"),
    ),
  );
  await mouse.moveTo(from);
  await mouse.down(from);
  return mouse;
}

final class _Linking implements GraphLinking {
  _Linking({required this.targets});

  final Set<String> targets;
  final did = <String>[];

  @override
  List<GraphOutlet> outletsOf(GraphIdentifier element) => [
    GraphOutlet(element: element, key: "next", label: "next"),
  ];

  @override
  GraphOutlet? outletOf(GraphEdge line) => outletsOf(line.source).single;

  @override
  Set<GraphIdentifier> targetsOf(GraphOutlet outlet) => {
    for (final id in targets) GraphIdentifier(id),
  };

  @override
  void connect(GraphOutlet outlet, GraphIdentifier target) =>
      did.add("connect ${outlet.element.id} to ${target.id}");

  @override
  void reroute(GraphEdge line, GraphIdentifier target) =>
      did.add("reroute ${line.id} to ${target.id}");

  @override
  void cut(GraphEdge line) => did.add("cut ${line.id}");

  @override
  Future<void> Function(
    BuildContext context,
    GraphOutlet outlet,
    Offset at, {
    GraphEdge? into,
  })?
  get create =>
      (context, outlet, at, {into}) async => did.add(
        "create after ${outlet.element.id} at ${at.dx.round()}, "
        "${at.dy.round()}${into == null ? "" : " into ${into.id}"}",
      );
}
