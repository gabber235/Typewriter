import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _cell = 50.0;

void main() {
  testWidgets("dropping a node commits its snapped grid position", (
    tester,
  ) async {
    final (:panel, :moves, resizes: _) = await tester.pumpCommittingGraph([
      graphNode("A", x: 2, y: 3, body: const DraggableGraphNode("A")),
    ]);

    await panel.graph.drag("A", const Offset(_cell * 1, _cell * 2));

    expect(moves, hasLength(1));
    expect(moves.single.single.id, const GraphIdentifier("A"));
    expect((moves.single.single.x, moves.single.single.y), (3, 5));
  });

  for (final (distance, cells) in [(24.0, 0), (25.0, 1)]) {
    testWidgets("a drag of $distance pixels rounds to $cells cells", (
      tester,
    ) async {
      final (:panel, :moves, resizes: _) = await tester.pumpCommittingGraph([
        graphNode("Snap", body: const DraggableGraphNode("Snap")),
      ]);

      await panel.graph.drag(
        "Snap",
        Offset(distance, 0),
        at: const Offset(1, 1),
      );

      expect(moves, hasLength(1));
      expect((moves.single.single.x, moves.single.single.y), (cells, 0));
    });
  }

  testWidgets("dragging a carrier moves what lies on it, in one change", (
    tester,
  ) async {
    final (:panel, :moves, resizes: _) = await tester.pumpCommittingGraph([
      graphNode(
        "Parent",
        x: 1,
        y: 1,
        cells: 4,
        carries: true,
        body: const DraggableGraphNode("Parent"),
      ),
      graphNode(
        "Child",
        x: 2,
        y: 2,
        cells: 1,
        body: const DraggableGraphNode("Child"),
      ),
    ]);

    await panel.graph.drag(
      "Parent",
      const Offset(_cell * 2, _cell * 1),
      at: const Offset(_cell * 3.5, _cell * 3.5),
    );

    expect(moves, hasLength(1));
    expect(
      {for (final move in moves.single) move.id.id: (move.x, move.y)},
      {"Parent": (3, 2), "Child": (4, 3)},
    );
  });

  testWidgets("the place that shows is where it lands, also after a move", (
    tester,
  ) async {
    var at = (2, 2);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        StatefulBuilder(
          builder: (context, setState) => SizedBox.square(
            dimension: 600,
            child: Graph(
              data: GraphData(
                cellSize: _cell,
                edges: const [],
                elements: [
                  graphNode(
                    "A",
                    x: at.$1,
                    y: at.$2,
                    body: const DraggableGraphNode("A"),
                  ),
                ],
              ),
              onElementsMoved: (moves) =>
                  setState(() => at = (moves.single.x, moves.single.y)),
            ),
          ),
        ),
      ),
    );
    await panel.settle();
    await panel.graph.drag("A", const Offset(0, _cell * 3));
    expect(at, (2, 5));

    final gesture = await panel.graph.grab("A");
    await gesture.moveBy(const Offset(_cell, _cell));
    await tester.pump();
    final shown = tester
        .renderObject<RenderGraphSurface>(find.byType(GraphSurface))
        .hold
        .value
        .slots
        .values
        .single;
    await gesture.up();
    await panel.settle();

    expect(shown.topLeft / _cell, Offset(at.$1.toDouble(), at.$2.toDouble()));
  });

  testWidgets("dropping an element the graph does not know commits nothing", (
    tester,
  ) async {
    final (:panel, :moves, resizes: _) = await tester.pumpCommittingGraph([
      graphNode(
        "Stranger",
        body: const DraggableGraphNode("Stranger", id: "unknown"),
      ),
    ]);

    await panel.graph.drag("Stranger", const Offset(80, 40));

    expect(moves, isEmpty);
  });
}
