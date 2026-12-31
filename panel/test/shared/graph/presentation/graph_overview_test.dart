import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const window = Size(600, 400);
  GraphElement node(String id, int x, int y) =>
      graphElement(id, x: x, y: y, width: 4, height: 2);
  GraphData data(List<GraphElement> elements) =>
      GraphData(cellSize: 20, elements: elements, edges: const []);

  Future<(PanelDriver, ValueNotifier<GraphData>)> show(
    WidgetTester tester,
    GraphData first, {
    bool motion = false,
  }) async {
    final graph = ValueNotifier(first);
    addTearDown(graph.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox.fromSize(
          size: window,
          child: ValueListenableBuilder(
            valueListenable: graph,
            builder: (_, data, _) =>
                Graph(framing: GraphFraming.overview, data: data),
          ),
        ),
      ),
      motion: motion,
    );
    return (panel, graph);
  }

  testWidgets("an overview shows all of a graph that can still be read", (
    tester,
  ) async {
    final (panel, _) = await show(
      tester,
      data([node("First", 0, 0), node("Last", 30, 15)]),
    );

    final graph = tester.getRect(find.byType(Graph));
    for (final name in ["First", "Last"]) {
      final rect = panel.graph.rectOf(name);
      expect(graph.contains(rect.topLeft), isTrue, reason: name);
      expect(graph.contains(rect.bottomRight), isTrue, reason: name);
    }
  });

  testWidgets("an element that has to make room glides to its new place", (
    tester,
  ) async {
    final (panel, graph) = await show(
      tester,
      data([node("Stays", 0, 0), node("Moves", 0, 4)]),
      motion: true,
    );
    final stays = panel.graph.rectOf("Stays");
    final from = panel.graph.rectOf("Moves");

    graph.value = data([
      node("Stays", 0, 0),
      node("New", 0, 4),
      node("Moves", 0, 8),
    ]);
    await tester.pump();
    expect(panel.graph.rectOf("Moves"), from);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final way = panel.graph.rectOf("Moves");
    expect(way.top, greaterThan(from.top));
    await panel.settle();

    final there = panel.graph.rectOf("Moves");
    expect(way.top, lessThan(there.top));
    expect(there.top - from.top, closeTo(there.height * 2, 0.5));
    expect(panel.graph.rectOf("Stays"), stays);
  });

  testWidgets("a selected card without focus stays in sight when a pane opens "
      "beside the overview in the same frame", (tester) async {
    final width = ValueNotifier(800.0);
    addTearDown(width.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder(
            valueListenable: width,
            builder: (_, width, _) => SizedBox(
              width: width,
              height: 400,
              child: Graph(
                framing: GraphFraming.overview,
                data: data([node("First", 0, 0), node("Last", 30, 0)]),
              ),
            ),
          ),
        ),
      ),
    );

    panel.world.container.read(selectionProvider.notifier).selectAll([
      GraphSelectableIdentifier(id: "Last"),
    ]);
    width.value = 360;
    await panel.settle();

    final graph = tester.getRect(find.byType(Graph));
    final card = panel.graph.rectOf("Last");
    expect(graph.contains(card.topLeft), isTrue);
    expect(graph.contains(card.bottomRight), isTrue);
  });
}
