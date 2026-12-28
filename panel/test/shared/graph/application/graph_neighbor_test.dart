import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  GraphElement element(
    String id,
    int x,
    int y, {
    int width = 4,
    int height = 2,
    bool takesFocus = true,
  }) => GraphElement(
    id: GraphIdentifier(id),
    x: x,
    y: y,
    width: width,
    height: height,
    takesFocus: takesFocus,
    builder: (_) => const SizedBox.shrink(),
  );
  // Two columns of cards. The first card holds two parts.
  final layout = const GraphLayoutEngine().build(
    data: GraphData(
      cellSize: 10,
      elements: [
        element("caption", 0, -4, takesFocus: false),
        element("host", 0, 0, height: 6),
        element("realm", 0, 2),
        element("engine", 0, 4),
        element("below", 1, 8),
        element("beside", 6, 0),
        element("far", 60, 3),
      ],
      edges: const [],
    ),
  );
  String? step(String from, TraversalDirection direction) =>
      graphNeighbor(layout, GraphIdentifier(from), direction)?.id;

  test("going down walks through what runs on a host to the next one", () {
    expect(step("host", TraversalDirection.down), "realm");
    expect(step("realm", TraversalDirection.down), "engine");
    expect(step("engine", TraversalDirection.down), "below");
    expect(step("below", TraversalDirection.down), isNull);
  });

  test("going up walks the same way back", () {
    expect(step("below", TraversalDirection.up), "engine");
    expect(step("engine", TraversalDirection.up), "realm");
    expect(step("realm", TraversalDirection.up), "host");
    expect(step("host", TraversalDirection.up), isNull);
  });

  test("going aside reaches the next column at the same height", () {
    expect(step("host", TraversalDirection.right), "beside");
    expect(step("beside", TraversalDirection.left), "host");
    expect(step("beside", TraversalDirection.right), "far");
  });
}
