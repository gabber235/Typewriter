import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  /// Two cards with one line between them, so far apart that only one shows.
  Future<PanelDriver> pumpFar(
    WidgetTester tester, {
    bool resizes = false,
  }) async {
    GraphElement card(String name, int x) => GraphElement(
      id: GraphIdentifier(name),
      x: x,
      y: 2,
      width: 4,
      height: 1,
      builder: (_) => SelectableScope(
        id: GraphSelectableIdentifier(id: name),
        child: Focus(child: GraphNode(name)),
      ),
      sketch: GraphSketch(
        label: name,
        ground: Colors.teal,
        ink: Colors.white,
        shape: const RoundedRectangleBorder(),
        labelAt: const Offset(50, 18),
        labelSize: 13,
      ),
    );
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 800,
          height: 600,
          child: Graph(
            data: GraphData(
              cellSize: 50,
              elements: [card("start", 0), card("end", 60)],
              edges: const [
                GraphEdge(
                  id: "line",
                  source: GraphIdentifier("start"),
                  target: GraphIdentifier("end"),
                  color: Colors.grey,
                ),
              ],
            ),
            linking: _TwoWays(),
            onElementsResized: resizes ? (_) {} : null,
            selectableFor: (id) => GraphSelectableIdentifier(id: id.id),
          ),
        ),
      ),
    );
    await panel.settle();
    return panel;
  }

  bool shows(PanelDriver panel, String card) =>
      panel.graph.hasNode(card) &&
      panel.tester
          .getRect(find.byType(Graph))
          .overlaps(panel.graph.rectOf(card));

  Future<TestGesture> pointAtLine(PanelDriver panel) async {
    final mouse = await panel.tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      panel.graph.rectOf("start").centerRight + const Offset(160, 0),
    );
    await panel.settle();
    return mouse;
  }

  testWidgets("a line that runs out of view leads to its far end", (
    tester,
  ) async {
    final panel = await pumpFar(tester);
    expect(shows(panel, "end"), isFalse);
    await pointAtLine(panel);

    final view = tester.getRect(find.byType(Graph));
    final cut = tester.getRect(find.bySemanticsLabel("Cut this line"));
    expect(view.contains(cut.center), isTrue);

    await panel.tapOn(find.bySemanticsLabel("Go to end"));

    expect(shows(panel, "end"), isTrue);
    expect(shows(panel, "start"), isFalse);
  });

  testWidgets("the keyboard follows a line, and signposts show the way back", (
    tester,
  ) async {
    final panel = await pumpFar(tester);
    SelectableScope.focusWithin(FocusManager.instance.rootScope, "start");
    await panel.settle();
    expect(find.bySemanticsLabel("Go to end"), findsOne);

    await panel.press(LogicalKeyboardKey.keyG);
    expect(shows(panel, "end"), isTrue);
    expect(find.bySemanticsLabel("Go to start"), findsOne);

    await panel.graph.shiftPress(LogicalKeyboardKey.keyG);
    expect(shows(panel, "start"), isTrue);
  });

  testWidgets("the grips for new lines and the one that resizes never lie over "
      "each other", (tester) async {
    final panel = await pumpFar(tester, resizes: true);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(panel.graph.rectOf("start").center);
    await panel.settle();

    Rect grip(String label) => tester.getRect(
      find.byWidgetPredicate(
        (it) =>
            it is Semantics && (it.properties.label ?? "").startsWith(label),
      ),
    );
    final grips = [
      grip("Drag to connect next"),
      grip("Drag to connect otherwise"),
      tester.getRect(panel.graph.resizeHandle.first),
    ];
    for (final (index, one) in grips.indexed) {
      expect(one.shortestSide, greaterThanOrEqualTo(19));
      for (final other in grips.skip(index + 1)) {
        expect(one.deflate(0.1).overlaps(other), isFalse);
      }
    }
  });
}

final class _TwoWays implements GraphLinking {
  @override
  List<GraphOutlet> outletsOf(GraphIdentifier element) => [
    for (final name in ["next", "otherwise"])
      GraphOutlet(
        element: element,
        key: name,
        label: name,
        at: outletPlace(name, among: ["next", "otherwise"]),
      ),
  ];

  @override
  GraphOutlet? outletOf(GraphEdge line) => outletsOf(line.source).first;

  @override
  Set<GraphIdentifier> targetsOf(GraphOutlet outlet) => const {};

  @override
  void connect(GraphOutlet outlet, GraphIdentifier target) {}

  @override
  void reroute(GraphEdge line, GraphIdentifier target) {}

  @override
  void cut(GraphEdge line) {}

  @override
  Null get create => null;
}
