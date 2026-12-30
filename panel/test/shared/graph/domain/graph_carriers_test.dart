import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

GraphElement _area(String id, int x, int y, int width, int height) =>
    graphElement(id, x: x, y: y, width: width, height: height, carries: true);

const _a = GraphIdentifier("a");
const _big = GraphIdentifier("big");
const _small = GraphIdentifier("small");

void main() {
  for (final (x, holder, why) in [
    (0, _big, "all of it is on it"),
    (7, _big, "its middle is on it"),
    (8, null, "its middle is on the edge"),
    (9, null, "less than half of it is on it"),
  ]) {
    test("a card at $x is ${holder == null ? "not " : ""}on it: $why", () {
      final carriers = GraphCarriers([
        _area("big", 0, 0, 10, 10),
        graphElement("a", x: x, y: 2, width: 4),
      ]);

      expect(carriers.holderOf(_a), holder);
    });
  }

  test("the smallest carrier under a card owns it, and lies on the larger", () {
    final carriers = GraphCarriers([
      _area("big", 0, 0, 20, 20),
      _area("small", 2, 2, 6, 6),
      graphElement("a", x: 3, y: 3),
    ]);

    expect(carriers.holderOf(_a), _small);
    expect(carriers.holderOf(_small), _big);
    expect(carriers.holderOf(_big), isNull);
    expect(carriers.withLoad({_big}), {_big, _small, _a});
    expect(carriers.withLoad({_small}), {_small, _a});
    expect(carriers.withLoad({_a}), {_a});
  });

  test("two carriers as large as each other carry each other never", () {
    final carriers = GraphCarriers([
      _area("big", 0, 0, 6, 6),
      _area("small", 1, 1, 6, 6),
    ]);

    expect(carriers.withLoad({_big}), {_big});
    expect(carriers.withLoad({_small}), {_small});
  });

  test(
    "a held card shows where it joins, and one that is carried does not",
    () {
      final carriers = GraphCarriers([
        _area("big", 0, 0, 10, 10),
        _area("small", 30, 0, 6, 6),
        graphElement("a", x: 31, y: 1),
      ]);

      expect(carriers.grounds({_a}, (0, 0)), {_small});
      expect(carriers.grounds({_a}, (-29, 0)), {_big});
      expect(carriers.grounds({_a}, (10, 0)), isEmpty);
      expect(carriers.grounds({_small, _a}, (0, 0)), isEmpty);
      expect(carriers.grounds({_small, _a}, (-28, 1)), {_big});
    },
  );

  test("carriers are drawn first, the largest below the others", () {
    final elements = [
      graphElement("a"),
      _area("small", 0, 0, 3, 3),
      _area("big", 0, 0, 9, 9),
    ]..sort();

    expect(elements.map((it) => it.id), [_big, _small, _a]);
  });
}
