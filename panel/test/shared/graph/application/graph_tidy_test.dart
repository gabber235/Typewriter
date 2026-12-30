import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

GraphIdentifier _id(Object id) => GraphIdentifier("$id");
GraphGridRect _card(int x, int y, {int width = 4, int height = 1}) =>
    GraphGridRect(x: x, y: y, width: width, height: height);

void main() {
  test("a chain reads from left to right in one row", () {
    final placed = const GraphTidy().place(
      cards: {
        _id("first"): _card(3, 9),
        _id("second"): _card(0, 0),
        _id("third"): _card(1, 4),
      },
      links: [(_id("first"), _id("second")), (_id("second"), _id("third"))],
    );

    expect(placed.values.map((it) => it.y).toSet(), hasLength(1));
    expect(placed[_id("second")]!.x, greaterThan(placed[_id("first")]!.right));
    expect(placed[_id("third")]!.x, greaterThan(placed[_id("second")]!.right));
  });

  test("what follows a card stands around its row in the order it had", () {
    final placed = const GraphTidy().place(
      cards: {
        _id("start"): _card(0, 0),
        _id("upper"): _card(9, 2),
        _id("lower"): _card(5, 7),
      },
      links: [(_id("start"), _id("lower")), (_id("start"), _id("upper"))],
    );

    expect(placed[_id("upper")]!.y, lessThan(placed[_id("lower")]!.y));
    expect(placed[_id("upper")]!.x, placed[_id("lower")]!.x);
  });

  test("a flow downwards stands from top to bottom", () {
    final placed = const GraphTidy(flowsDown: true).place(
      cards: {_id("a"): _card(0, 0), _id("b"): _card(8, 0)},
      links: [(_id("a"), _id("b"))],
    );

    expect(placed[_id("a")]!.x, placed[_id("b")]!.x);
    expect(placed[_id("b")]!.y, greaterThan(placed[_id("a")]!.bottom));
  });

  test("a tidy page stays as it is", () {
    final random = Random(3);
    final cards = {
      for (var i = 0; i < 40; i++)
        _id(i): _card(random.nextInt(60), random.nextInt(40)),
    };
    final links = [
      for (var i = 1; i < 40; i++)
        if (i % 9 != 0) (_id(random.nextInt(i)), _id(i)),
    ];
    final once = const GraphTidy().place(cards: cards, links: links);

    expect(const GraphTidy().place(cards: once, links: links), once);
  });

  test("no two cards touch, also with circles and 300 cards", () {
    final random = Random(11);
    final cards = {
      for (var i = 0; i < 300; i++)
        _id(i): _card(
          random.nextInt(80),
          random.nextInt(80),
          width: 2 + random.nextInt(4),
          height: 1 + random.nextInt(2),
        ),
    };
    final links = [
      for (var i = 0; i < 380; i++)
        (_id(random.nextInt(300)), _id(random.nextInt(300))),
    ];
    final placed = const GraphTidy()
        .place(cards: cards, links: links)
        .values
        .toList();

    expect(placed, hasLength(300));
    for (final (index, card) in placed.indexed) {
      for (final other in placed.skip(index + 1)) {
        expect(card.overlaps(other, gap: 1), isFalse);
      }
    }
  });

  group("with carriers", () {
    GraphElement element(
      String id,
      int x,
      int y, {
      int width = 4,
      int height = 1,
      bool carries = false,
    }) => GraphElement(
      id: _id(id),
      x: x,
      y: y,
      width: width,
      height: height,
      carries: carries,
      builder: (_) => const SizedBox.shrink(),
    );
    GraphEdge line(String from, String to) => GraphEdge(
      id: "$from to $to",
      source: _id(from),
      target: _id(to),
      color: Colors.grey,
    );
    GraphData tidied(GraphData data) {
      final moves = {for (final move in graphTidied(data)) move.id: move};
      return GraphData(
        cellSize: data.cellSize,
        edges: data.edges,
        elements: [
          for (final it in data.elements)
            it.copyWith(x: moves[it.id]?.x ?? it.x, y: moves[it.id]?.y ?? it.y),
        ],
      );
    }

    test("what lies on one stays on it, and the carriers follow the lines", () {
      final after = tidied(
        GraphData(
          cellSize: 50,
          elements: [
            element("early", 0, 0, width: 12, height: 6, carries: true),
            element("a", 1, 1),
            element("b", 6, 3),
            element("late", 3, 20, width: 6, height: 4, carries: true),
            element("c", 4, 21),
          ],
          edges: [line("a", "b"), line("b", "c")],
        ),
      );
      final places = {for (final it in after.elements) it.id.id: it.place};

      final carriers = GraphCarriers(after.elements);
      expect(
        {
          for (final id in ["a", "b", "c"]) id: carriers.holderOf(_id(id))?.id,
        },
        {"a": "early", "b": "early", "c": "late"},
      );
      expect(places["b"]!.y, places["a"]!.y);
      expect(places["late"]!.x, greaterThan(places["early"]!.right));
      expect(graphTidied(after), isEmpty);
    });

    test("what would no longer fit on one stays as it was on it", () {
      final after = tidied(
        GraphData(
          cellSize: 50,
          elements: [
            element("narrow", 0, 0, width: 6, height: 6, carries: true),
            element("a", 1, 1),
            element("b", 1, 3),
          ],
          edges: [line("a", "b")],
        ),
      );

      expect(
        [for (final it in after.elements) (it.x, it.y)],
        [(0, 0), (1, 1), (1, 3)],
      );
    });
  });
}
