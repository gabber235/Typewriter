import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  GraphElement node(String id, int x, int y) =>
      graphElement(id, x: x, y: y, width: 4, height: 2);
  final far = [node("First", 0, 0), node("Last", 100, 60)];
  final near = [node("First", 0, 0), node("Last", 8, 6)];

  Future<PanelDriver> show(
    WidgetTester tester,
    List<GraphElement> elements, {
    GraphFraming framing = GraphFraming.overview,
    Size size = const Size(700, 500),
    GraphCanvasBuilder? canvas,
    Widget? above,
    bool motion = false,
  }) => tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?above,
          SizedBox.fromSize(
            size: size,
            child: Graph(
              framing: framing,
              canvasBuilder: canvas,
              data: GraphData(
                cellSize: 20,
                elements: elements,
                edges: const [],
              ),
            ),
          ),
        ],
      ),
    ),
    motion: motion,
  );
  final map = find.descendant(
    of: find.byType(GraphMinimap),
    matching: find.byType(CustomPaint),
  );
  double shown(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(GraphMinimap),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;
  bool holds(WidgetTester tester, PanelDriver panel, String name) {
    final graph = tester.getRect(find.byType(Graph));
    final rect = panel.graph.rectOf(name);
    return graph.contains(rect.topLeft) && graph.contains(rect.bottomRight);
  }

  for (final framing in GraphFraming.values) {
    testWidgets("a click on the ground of a ${framing.name} graph shows all, "
        "and then the map steps back", (tester) async {
      final panel = await show(tester, far, framing: framing);
      expect(shown(tester), 1);

      await tester.tapAt(
        tester.getRect(find.byType(Graph)).topRight + const Offset(-20, 20),
      );
      await panel.settle();

      expect(shown(tester), 0);
      expect(holds(tester, panel, "First"), isTrue);
      expect(holds(tester, panel, "Last"), isTrue);
    });
  }

  testWidgets("a held element goes along on the map", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 700,
          height: 500,
          child: Graph(
            data: GraphData(
              cellSize: 20,
              elements: [
                graphNode(
                  "first",
                  cells: 4,
                  body: const DraggableGraphNode("First", id: "first"),
                ),
                node("Last", 100, 60),
              ],
              edges: const [],
            ),
            onElementsMoved: (_) {},
          ),
        ),
      ),
    );
    Rect? held() {
      Rect? at;
      for (final paint in tester.widgetList<CustomPaint>(map)) {
        final canvas = TestRecordingCanvas();
        paint.painter!.paint(canvas, tester.getSize(map.first));
        final drawn = [
          for (final call in canvas.invocations)
            if (call.invocation.memberName == #drawRRect)
              call.invocation.positionalArguments.first as RRect,
        ];
        // What is held has a layer with nothing else in it.
        if (drawn.length == 1) at = drawn.single.outerRect;
      }
      return at;
    }

    expect(held(), isNull);
    final hand = await panel.graph.grab("First");
    await hand.moveBy(const Offset(30, 0));
    await tester.pump();
    await tester.pump();
    final before = held()!;
    await hand.moveBy(const Offset(200, 0));
    await tester.pump();
    await tester.pump();
    expect(held()!.left, greaterThan(before.left));
    expect(held()!.top, before.top);

    await hand.up();
    await panel.settle();
    expect(held(), isNull);
  });

  testWidgets("the map is not there while everything shows", (tester) async {
    await show(tester, near);
    expect(shown(tester), 0);
  });

  testWidgets("a small place keeps its corner", (tester) async {
    await show(tester, far, size: const Size(380, 300));
    expect(shown(tester), 0);
  });

  testWidgets("a press on the map goes there and a drag goes along", (
    tester,
  ) async {
    final panel = await show(tester, far, motion: true);
    final area = tester.getRect(map);
    final last = area.bottomRight - const Offset(14, 14);
    final gesture = await tester.startGesture(last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(panel.graph.hasNode("Last"), isFalse, reason: "it glides there");
    await panel.settle();
    expect(holds(tester, panel, "Last"), isTrue);

    await gesture.moveTo(area.topLeft + const Offset(12, 12));
    await panel.settle();
    expect(holds(tester, panel, "First"), isTrue);
    await gesture.up();
    await panel.settle();
    expect(holds(tester, panel, "First"), isTrue, reason: "no ground click");
  });

  testWidgets("a double click on the map shows all", (tester) async {
    final panel = await show(tester, far);
    final last = tester.getRect(map).bottomRight - const Offset(14, 14);
    await tester.tapAt(last);
    await tester.pump(const Duration(milliseconds: 120));
    final second = await tester.startGesture(last);
    await tester.pump(const Duration(milliseconds: 16));
    // A hand is never quite still.
    await second.moveBy(const Offset(1, 1));
    await second.up();
    await panel.settle();
    expect(holds(tester, panel, "First"), isTrue);
    expect(holds(tester, panel, "Last"), isTrue);
  });

  testWidgets("grabbing the lit part does not move it", (tester) async {
    final panel = await show(tester, far);
    final before = panel.graph.rectOf("First");
    final gesture = await tester.startGesture(
      tester.getRect(map).topLeft + const Offset(18, 18),
    );
    await panel.settle();
    expect(panel.graph.rectOf("First"), before);
    await gesture.up();
  });

  testWidgets("what is dropped on the map falls on the graph", (tester) async {
    final dropped = <String>[];
    await show(
      tester,
      far,
      above: const Draggable(
        data: "book",
        feedback: SizedBox.square(dimension: 10),
        child: SizedBox(
          key: Key("book"),
          width: 60,
          height: 40,
          child: Text("b"),
        ),
      ),
      canvas: (_, _, canvas) => DragTarget<String>(
        onAcceptWithDetails: (details) => dropped.add(details.data),
        builder: (_, _, _) => canvas,
      ),
    );
    final drag = await tester.startGesture(
      tester.getCenter(find.byKey(const Key("book"))),
    );
    await drag.moveBy(const Offset(0, 30));
    await drag.moveTo(tester.getCenter(map));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(dropped, ["book"]);
  });

  testWidgets("with a selection the first click on the ground puts that away, "
      "and the next one shows all", (tester) async {
    final (:panel, focusNodes: _, :calls) = await tester.pumpMovableGraph(
      ids: ["One", "Two"],
      selection: (nodes) => [nodes["One"]!],
    );
    await panel.graph.pan(const Offset(-120, 0), from: const Offset(0, 120));
    expect(
      panel.container.read(selectionProvider),
      hasLength(1),
      reason: "dragging the ground keeps it",
    );
    final before = panel.graph.rectOf("One");
    final ground = panel.graph.center + const Offset(0, 120);

    await tester.tapAt(ground);
    await panel.settle();
    expect(panel.container.read(selectionProvider), isEmpty);
    expect(panel.graph.rectOf("One"), before);

    await tester.tapAt(ground);
    await panel.settle();
    expect(panel.graph.rectOf("One"), isNot(before));
    expect(calls, isEmpty);
  });

  testWidgets("the bar in the corner steps aside for the selected card, and "
      "comes back when it is gone", (tester) async {
    final (:panel, focusNodes: _, calls: _) = await tester.pumpMovableGraph(
      ids: ["One", "Two"],
      selection: (nodes) => [nodes["One"]!],
    );
    double bar() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byType(GraphToolbar),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(bar(), 1);

    final place = tester.getRect(find.byType(Graph));
    final way = place.bottomLeft + const Offset(60, -30);
    await panel.graph.pan(way - panel.graph.rectOf("One").center);
    expect(panel.graph.rectOf("One").center, offsetMoreOrLessEquals(way));
    expect(bar(), 0);

    panel.container.read(selectionProvider.notifier).clear();
    await panel.settle();
    expect(bar(), 1);
  });

  testWidgets("the small map steps aside only for a note that reaches it", (
    tester,
  ) async {
    final height = ValueNotifier<double>(10);
    addTearDown(height.dispose);
    final elements = [node("First", 0, 0), node("Last", 28, 0)];
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 700,
          height: 500,
          child: Graph(
            framing: GraphFraming.overview,
            data: GraphData(cellSize: 20, elements: elements, edges: const []),
            trail: GraphTrail.of(
              ways: [
                GraphWay(
                  id: "run",
                  steps: [GraphStep(id: "1", element: elements.first.id)],
                ),
              ],
            ),
            noteOf: (_, element) => element == elements.first.id
                ? ValueListenableBuilder(
                    valueListenable: height,
                    builder: (_, height, _) =>
                        SizedBox(width: 60, height: height),
                  )
                : null,
          ),
        ),
      ),
    );
    double corner() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byType(GraphMinimap),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(corner(), 1);

    height.value = 120;
    await panel.settle();
    expect(corner(), 0);

    height.value = 10;
    await panel.settle();
    expect(corner(), 1);
  });
}
