import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const a = GraphIdentifier("a");
  const b = GraphIdentifier("b");

  test("a trail that goes on lights the line at once and the element at its "
      "end bit by bit, while what led to it cools", () {
    final before = GraphTrail(
      elements: {a: const GraphGlow()},
      lines: const {},
    );
    final now = GraphTrail(
      elements: {
        a: const GraphGlow(heat: 0.5),
        b: const GraphGlow(alive: true),
      },
      lines: const {"a to b": 1},
    );

    GraphTrail at(double turned) => GraphTrail.between(before, now, turned);

    expect(at(0).lines, now.lines);
    expect(at(0).elements[a], const GraphGlow());
    expect(at(0).elements[b]!.shows, 0);
    expect(at(0.5).elements[a]!.heat, 0.75);
    expect(at(0.5).elements[b]!.shows, 0.5);
    expect(at(1), now);
  });

  test("what a trail leaves behind goes out bit by bit", () {
    final before = GraphTrail(
      elements: {a: const GraphGlow(), b: const GraphGlow(alive: true)},
      lines: const {},
    );
    final now = GraphTrail(elements: {a: const GraphGlow()}, lines: const {});

    final half = GraphTrail.between(before, now, 0.5);

    expect(half.elements[b]!.shows, 0.5);
    expect(half.elements[b]!.alive, isFalse);
    expect(GraphTrail.between(before, now, 1).elements, isNot(contains(b)));
  });
}
