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
}
