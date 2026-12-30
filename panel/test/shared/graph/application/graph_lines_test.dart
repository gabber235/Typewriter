import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  GraphLayoutResult layout(
    Map<String, (int, int)> cards,
    List<(String, String)> lines, {
    String? label,
  }) => const GraphLayoutEngine().build(
    data: GraphData(
      cellSize: 50,
      elements: [
        for (final MapEntry(:key, value: (x, y)) in cards.entries)
          GraphElement(
            id: GraphIdentifier(key),
            x: x,
            y: y,
            width: 4,
            height: 1,
            builder: (_) => const SizedBox.shrink(),
          ),
      ],
      edges: [
        for (final (from, to) in lines)
          GraphEdge(
            id: "$from to $to",
            source: GraphIdentifier(from),
            target: GraphIdentifier(to),
            color: Colors.grey,
            label: label,
          ),
      ],
    ),
  );

  List<Rect> stretches(GraphPlacedEdge line) => [
    for (var i = 1; i < line.path.length; i++)
      Rect.fromPoints(line.path[i - 1], line.path[i]),
  ];

  group("lines in one gap", () {
    test("run beside each other when they have nothing in common", () {
      final placed = layout(
        {"a": (0, 0), "b": (0, 2), "c": (6, 6), "d": (6, 8)},
        [("a", "c"), ("b", "d")],
      ).edges;

      final [one, other] = [
        for (final line in placed)
          stretches(line).firstWhere((it) => it.width == 0).left,
      ];
      expect((one - other).abs(), greaterThanOrEqualTo(6));
    });

    test("stay one line where they leave from one card", () {
      final placed = layout(
        {"a": (0, 0), "c": (6, 6), "d": (6, 8)},
        [("a", "c"), ("a", "d")],
      ).edges;

      expect(placed.first.path[1], placed.last.path[1]);
    });
  });

  test(
    "a label touches no line, arrow or card, however near the cards are",
    () {
      for (var apart = 1; apart <= 8; apart++) {
        for (var down = 0; down <= 4; down++) {
          final result = layout(
            {
              "a": (0, 0),
              "b": (4 + apart, down),
              "c": (4 + apart, down + 2),
              "d": (4 + apart, down + 4),
            },
            [("a", "b"), ("a", "c"), ("a", "d")],
            label: "25%",
          );
          final places = GraphLabels().place(
            result.edges,
            result.paintOrder.map((it) => it.bounds),
            measure: (_) => const Size(24, 15),
          );

          final shown = places.values.nonNulls.toList();
          expect(shown, hasLength(3), reason: "$apart apart, $down down");
          for (final area in shown) {
            for (final line in result.edges) {
              for (final stretch in stretches(line)) {
                expect(area.overlaps(stretch.inflate(4.5)), isFalse);
              }
            }
            for (final card in result.paintOrder) {
              expect(area.overlaps(card.bounds), isFalse);
            }
          }
        }
      }
    },
  );

  test("a line runs straight over a carrier and does not go around it", () {
    GraphElement element(String id, int x, int y, {bool carries = false}) =>
        GraphElement(
          id: GraphIdentifier(id),
          x: x,
          y: y,
          width: 4,
          height: carries ? 7 : 1,
          carries: carries,
          builder: (_) => const SizedBox.shrink(),
        );
    final placed = const GraphLayoutEngine().build(
      data: GraphData(
        cellSize: 50,
        elements: [
          element("ground", 6, -3, carries: true),
          element("a", 0, 0),
          element("b", 12, 0),
        ],
        edges: const [
          GraphEdge(
            id: "line",
            source: GraphIdentifier("a"),
            target: GraphIdentifier("b"),
            color: Colors.grey,
          ),
        ],
      ),
    );

    expect({for (final corner in placed.edges.single.path) corner.dy}, {25.0});
  });

  test("a label steps aside for a line that comes to run through it", () {
    final labeled = layout(
      {"a": (0, 0), "b": (12, 0)},
      [("a", "b")],
      label: "25%",
    ).edges.single;
    final across = layout(
      {"c": (3, -4), "d": (12, 4)},
      [("c", "d")],
    ).edges.single;
    final labels = GraphLabels();
    Rect? place(List<GraphPlacedEdge> lines) => labels.place(
      lines,
      const [],
      measure: (_) => const Size(60, 15),
    )[labeled];
    bool crossed(Rect area) => stretches(across).any(area.inflate(1).overlaps);

    expect(crossed(place([labeled])!), isTrue);
    expect(crossed(place([labeled, across])!), isFalse);
  });
}
