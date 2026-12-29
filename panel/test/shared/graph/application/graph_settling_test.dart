import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  GraphIdentifier id(String name) => GraphIdentifier(name);
  GraphGridRect card(int x, int y) =>
      GraphGridRect(x: x, y: y, width: 4, height: 1);

  /// Where the cards named in [cards] settle, by their name.
  Map<String, (int, int)> settle({
    Map<String, GraphGridRect> others = const {},
    List<(String, String)> links = const [],
    Map<String, GraphGridRect>? cards,
    Offset? near,
    bool flowsDown = false,
  }) {
    // Where a card stood on the page it comes from says nothing here.
    final arriving = cards ?? {"new": card(70, 90)};
    final standing = {
      for (final MapEntry(:key, :value) in others.entries) id(key): value,
    };
    final placed =
        GraphSettling(
          others: standing,
          links: [for (final (from, to) in links) (id(from), id(to))],
          near: near,
        ).place({
          for (final MapEntry(:key, :value) in arriving.entries) id(key): value,
        }, flowsDown: flowsDown);
    for (final there in placed.values) {
      expect(
        standing.values.where((it) => it.overlaps(there, gap: 1)),
        isEmpty,
      );
    }
    return {
      for (final MapEntry(:key, :value) in placed.entries)
        key.id: (value.x, value.y),
    };
  }

  test("follows right after what leads to it, in line", () {
    expect(settle(others: {"a": card(0, 2)}, links: [("a", "new")]), {
      "new": (5, 2),
    });
  });

  test("stands right before what it leads to, in line", () {
    expect(settle(others: {"b": card(20, 2)}, links: [("new", "b")]), {
      "new": (15, 2),
    });
  });

  test("stands in the middle between the two it links", () {
    expect(
      settle(
        others: {"a": card(0, 0), "b": card(14, 0)},
        links: [("a", "new"), ("new", "b")],
      ),
      {"new": (7, 0)},
    );
  });

  test("stands just below the two it links when there is no room between", () {
    final there = settle(
      others: {"a": card(0, 0), "b": card(5, 0)},
      links: [("a", "new"), ("new", "b")],
    )["new"]!;
    expect(there.$2, 2);
    expect(there.$1, inInclusiveRange(0, 5));
  });

  test("goes beside what already follows, and covers no line", () {
    expect(
      settle(
        others: {"a": card(0, 0), "b": card(14, 0)},
        links: [("a", "b"), ("a", "new")],
      ),
      {"new": (5, 2)},
    );
  });

  test("without links it settles near where a person looked", () {
    final there = settle(
      others: {"a": card(0, 0), "b": card(40, 40)},
      near: const Offset(42, 40.5),
    )["new"]!;
    expect((there.$1 - 40).abs() + (there.$2 - 40).abs(), lessThanOrEqualTo(3));
  });

  test("without links on a page nobody saw it stands by the first card", () {
    expect(settle(others: {"a": card(3, 3), "b": card(50, 0)}), {
      "new": (3, 5),
    });
  });

  test("begins an empty page at its start", () {
    expect(settle(), {"new": (0, 0)});
  });

  test("several keep how they stand to each other", () {
    expect(
      settle(
        others: {"a": card(0, 0)},
        links: [("a", "one"), ("one", "two")],
        cards: {"one": card(70, 90), "two": card(75, 93)},
      ),
      {"one": (5, 0), "two": (10, 3)},
    );
  });

  test("goes down on a page that reads down", () {
    expect(
      settle(others: {"a": card(2, 0)}, links: [("a", "new")], flowsDown: true),
      {"new": (2, 2)},
    );
  });

  test("a crowded page keeps it as near as there is room", () {
    final crowd = {
      for (var x = 0; x < 10; x++)
        for (var y = 0; y < 10; y++) "$x $y": card(x * 5, y * 2),
    };
    final there = settle(others: crowd, links: [("9 9", "new")])["new"]!;
    expect(there, (50, 18));
  });
}
