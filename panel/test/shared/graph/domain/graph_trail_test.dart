import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _a = GraphIdentifier("a");
const _b = GraphIdentifier("b");

GraphWay _way(String id, List<GraphIdentifier> elements) => GraphWay(
  id: id,
  steps: [
    for (final (index, element) in elements.indexed)
      GraphStep(id: "$index", element: element),
  ],
);

void main() {
  test("an element that lasts and did something shows both lights", () {
    final trail = GraphTrail.of(
      holds: {_a},
      ways: [
        _way("bell", [_a, _b]),
      ],
    );

    expect(trail.elements[_a], const GraphGlow(steady: 1, fresh: 1));
    expect(trail.elements[_b], const GraphGlow(fresh: 1));
  });

  test("older ways step back, and never go out", () {
    final shown = [
      for (var rank = 0; rank < 20; rank++) GraphTrail.freshOf(rank),
    ];

    expect(shown.take(3).toSet(), hasLength(3));
    expect(shown, shown.sorted((a, b) => b.compareTo(a)));
    expect(shown.last, greaterThan(0));
  });

  test("a light that ends goes out bit by bit and leaves the outline", () {
    final ways = [
      _way("bell", [_a]),
    ];
    final half = GraphTrail.between(
      GraphTrail.of(holds: {_a, _b}, ways: ways),
      GraphTrail.of(ways: ways),
      0.5,
    );

    expect(half.elements[_a], const GraphGlow(steady: 0.5, fresh: 1));
    expect(half.elements[_b], const GraphGlow(steady: 0.5));
  });
}
