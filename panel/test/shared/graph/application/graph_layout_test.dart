import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("GraphLayoutEngine", () {
    test("places move and resize previews", () {
      final data = GraphData(
        cellSize: 10,
        elements: [
          graphElement("moving", x: 1, y: 2, width: 2, height: 3),
          graphElement("resizing", x: 5, y: 6, width: 1, height: 1),
        ],
        edges: const [],
      );

      final layout = const GraphLayoutEngine().build(
        data: data,
        preview: GraphInteractionPreview(
          movingIds: {const GraphIdentifier("moving")},
          moveDelta: (2, -1),
          resize: const GraphResizePreview(
            id: GraphIdentifier("resizing"),
            width: 4,
            height: 2,
          ),
        ),
      );

      expect(
        layout.placementsById[const GraphIdentifier("moving")]!.bounds,
        const Rect.fromLTWH(30, 10, 20, 30),
      );
      expect(
        layout.placementsById[const GraphIdentifier("resizing")]!.bounds,
        const Rect.fromLTWH(50, 60, 40, 20),
      );
    });

    test("culls elements at viewport boundaries", () {
      final data = GraphData(
        cellSize: 10,
        elements: [
          graphElement("inside", x: 1, y: 1),
          graphElement("partial", x: 9, y: 9, width: 2, height: 2),
          graphElement("touching", x: 10, y: 2),
          graphElement("outside", x: 12, y: 12),
        ],
        edges: const [],
      );
      final layout = const GraphLayoutEngine().build(data: data);

      final visible = layout
          .visibleElements(const Rect.fromLTWH(0, 0, 100, 100))
          .map((placed) => placed.id.id)
          .toSet();

      expect(visible, {"inside", "partial"});
    });

    test("keeps elements inside viewport overscan", () {
      final data = GraphData(
        cellSize: 10,
        elements: [
          graphElement("near", x: 11, y: 2),
          graphElement("far", x: 31, y: 2),
        ],
        edges: const [],
      );
      final layout = const GraphLayoutEngine().build(data: data);

      final visible = layout
          .visibleElements(const Rect.fromLTWH(0, 0, 100, 100), overscan: 100)
          .map((placed) => placed.id.id)
          .toSet();

      expect(visible, {"near"});
    });

    test("retains requested elements outside viewport culling", () {
      final data = GraphData(
        cellSize: 10,
        elements: [graphElement("focused", x: 100, y: 100)],
        edges: const [],
      );
      final layout = const GraphLayoutEngine().build(data: data);

      final visible = layout
          .visibleElements(
            const Rect.fromLTWH(0, 0, 100, 100),
            retainedIds: const {"focused"},
          )
          .map((placed) => placed.id.id);

      expect(visible, ["focused"]);
    });

    test("orders by priority and computes an area weighted center", () {
      final data = GraphData(
        cellSize: 10,
        elements: [
          graphElement("high", x: 10, y: 0, priority: 2),
          graphElement("large", x: 0, y: 0, width: 4, height: 4, priority: 0),
          graphElement("middle", x: 5, y: 0, priority: 1),
        ],
        edges: const [],
      );
      final layout = const GraphLayoutEngine().build(data: data);

      expect(layout.paintOrder.map((placed) => placed.id.id), [
        "large",
        "middle",
        "high",
      ]);
      expect(layout.centerOfMass.dx, lessThan(55));
    });

    test("resolves every edge connection side from current data", () {
      final source = graphElement("source", x: 0, y: 0, width: 2, height: 2);
      final target = graphElement("target", x: 4, y: 4, width: 2, height: 2);
      final expected = {
        EdgeSide.top: const Offset(10, 0),
        EdgeSide.bottom: const Offset(10, 20),
        EdgeSide.left: const Offset(0, 10),
        EdgeSide.right: const Offset(20, 10),
      };

      for (final side in EdgeSide.values) {
        final data = GraphData(
          cellSize: 10,
          elements: [source, target],
          edges: [
            GraphEdge(
              id: "edge",
              source: source.id,
              target: target.id,
              color: Colors.red,
              sourceSide: side,
              targetSide: side,
            ),
          ],
        );
        final edge = const GraphLayoutEngine().build(data: data).edgesFor([
          source.id,
        ]).single;

        expect(edge.sourcePoint, expected[side]);
        expect(edge.targetPoint, expected[side]! + const Offset(40, 40));
      }
    });

    test(
      "places the edges between the same two elements beside each other",
      () {
        GraphEdge edge(String id, {WidgetBuilder? handle}) => GraphEdge(
          id: id,
          source: const GraphIdentifier("source"),
          target: const GraphIdentifier("target"),
          color: Colors.red,
          handle: handle,
        );
        List<GraphPlacedEdge> placed(int height, List<GraphEdge> edges) =>
            const GraphLayoutEngine()
                .build(
                  data: GraphData(
                    cellSize: 10,
                    elements: [
                      graphElement("source", height: height),
                      graphElement("target", x: 20, height: height),
                    ],
                    edges: edges,
                  ),
                )
                .edgesFor([const GraphIdentifier("source")]);
        List<double> heights(List<GraphPlacedEdge> edges) => [
          for (final edge in edges) edge.sourcePoint.dy,
        ];

        expect(heights(placed(10, [edge("one")])), [50]);
        final beside = placed(10, [edge("one"), edge("two"), edge("three")]);
        expect(heights(beside), [30, 50, 70]);
        expect([for (final edge in beside) edge.targetPoint.dy], [30, 50, 70]);
        for (final (first, second) in [
          (beside[0], beside[1]),
          (beside[1], beside[2]),
        ]) {
          expect(first.handleBounds.overlaps(second.handleBounds), isFalse);
        }
        // Too short a side still keeps every edge on it.
        expect(heights(placed(2, [edge("one"), edge("two")])), [5, 15]);
      },
    );

    test("shows the handles inside the viewport and the retained ones", () {
      GraphEdge edge(String id, String target, {bool handle = true}) =>
          GraphEdge(
            id: id,
            source: const GraphIdentifier("source"),
            target: GraphIdentifier(target),
            color: Colors.red,
            handle: handle ? (_) => const SizedBox() : null,
          );
      final layout = const GraphLayoutEngine().build(
        data: GraphData(
          cellSize: 10,
          elements: [
            graphElement("source"),
            graphElement("near", x: 5),
            graphElement("far", y: 100),
          ],
          edges: [
            edge("near", "near"),
            edge("plain", "near", handle: false),
            edge("far", "far"),
          ],
        ),
      );
      Set<String> shown([Set<String> retained = const {}]) => {
        for (final placed in layout.visibleHandles(
          [const GraphIdentifier("source")],
          const Rect.fromLTWH(0, 0, 100, 100),
          retainedIds: retained,
        ))
          placed.edge.id,
      };

      expect(shown(), {"near"});
      expect(shown({"far"}), {"near", "far"});
    });

    test("replaces and removes edges without retaining stale state", () {
      final elements = [
        graphElement("source", x: 0, y: 0),
        graphElement("target", x: 2, y: 0),
      ];
      GraphLayoutResult build(List<GraphEdge> edges) {
        return const GraphLayoutEngine().build(
          data: GraphData(cellSize: 10, elements: elements, edges: edges),
        );
      }

      final initial = build([
        const GraphEdge(
          id: "edge",
          source: GraphIdentifier("source"),
          target: GraphIdentifier("target"),
          color: Colors.red,
        ),
      ]);
      final replaced = build([
        const GraphEdge(
          id: "edge",
          source: GraphIdentifier("source"),
          target: GraphIdentifier("target"),
          color: Colors.blue,
          sourceSide: EdgeSide.bottom,
          targetSide: EdgeSide.top,
        ),
      ]);
      final removed = build(const []);

      expect(
        initial
            .edgesFor(elements.map((element) => element.id))
            .single
            .edge
            .color,
        Colors.red,
      );
      expect(
        replaced
            .edgesFor(elements.map((element) => element.id))
            .single
            .edge
            .color,
        Colors.blue,
      );
      expect(removed.edgesFor(elements.map((element) => element.id)), isEmpty);
    });
  });
}
