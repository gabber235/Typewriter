import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _router = GraphRouter(clearance: 25);

void main() {
  const source = Rect.fromLTWH(0, 0, 200, 50);

  List<Offset> route(Rect target, [List<Rect> between = const []]) =>
      _router.route(
        from: GraphLineEnd(source.centerRight, EdgeSide.right),
        to: GraphLineEnd(target.centerLeft, EdgeSide.left),
        obstacles: [source, target, ...between],
      );

  test("two cards in one row join with a straight line", () {
    expect(route(const Rect.fromLTWH(300, 0, 200, 50)), const [
      Offset(200, 25),
      Offset(300, 25),
    ]);
  });

  test("a card in another row is reached with two turns in the gap", () {
    expect(route(const Rect.fromLTWH(300, 200, 200, 50)), const [
      Offset(200, 25),
      Offset(225, 25),
      Offset(225, 225),
      Offset(300, 225),
    ]);
  });

  for (final gap in [40.0, 30.0, 12.0]) {
    test("a line to a card $gap away and lower turns once between them", () {
      final corners = route(Rect.fromLTWH(200 + gap, 80, 200, 50));

      expect(corners, [
        const Offset(200, 25),
        Offset(200 + gap / 2, 25),
        Offset(200 + gap / 2, 105),
        Offset(200 + gap, 105),
      ]);
    });
  }

  for (final (name, target) in const [
    ("touches", Rect.fromLTWH(200, 20, 200, 50)),
    ("overlaps", Rect.fromLTWH(120, 30, 200, 50)),
  ]) {
    test("a line to a card that $name its own goes the short way", () {
      expect(route(target), [
        const Offset(200, 25),
        Offset(200, target.centerLeft.dy),
        if (target.left != 200) target.centerLeft,
      ]);
    });
  }

  test("a line leads around the card that stands in its way", () {
    const wall = Rect.fromLTWH(300, 0, 200, 50);
    const target = Rect.fromLTWH(600, 0, 200, 50);
    final corners = route(target, [wall]);

    expect(corners.first, source.centerRight);
    expect(corners.last, target.centerLeft);
    expect(_crosses(corners, wall), isFalse);
  });

  test("a line keeps a whole turn away from the cards it passes", () {
    final row = [
      for (var x = 300.0; x < 1300; x += 250) Rect.fromLTWH(x, 100, 200, 50),
    ];
    final corners = route(const Rect.fromLTWH(1500, 200, 200, 50), row);

    for (final card in row) {
      expect(_crosses(corners, card.inflate(24)), isFalse, reason: "$corners");
    }
  });

  test(
    "a line back to an earlier card leaves and enters at the right sides",
    () {
      const target = Rect.fromLTWH(-400, 0, 200, 50);
      final corners = route(target);

      expect(corners[1].dx, greaterThan(source.right));
      expect(corners[corners.length - 2].dx, lessThan(target.left));
      expect(_crosses(corners.sublist(1, corners.length - 1), source), isFalse);
      expect(_crosses(corners.sublist(1, corners.length - 1), target), isFalse);
    },
  );

  test("a card that holds both ends does not turn the line away", () {
    expect(
      route(const Rect.fromLTWH(300, 0, 200, 50), [
        const Rect.fromLTWH(-50, -50, 700, 200),
      ]),
      hasLength(2),
    );
  });

  test("lines of one card turn at the same place", () {
    expect(
      route(const Rect.fromLTWH(400, 200, 200, 50))[1],
      route(const Rect.fromLTWH(400, 400, 200, 50))[1],
    );
  });

  test("lines downwards turn right below their card", () {
    final corners = _router.route(
      from: GraphLineEnd(source.bottomCenter, EdgeSide.bottom),
      to: const GraphLineEnd(Offset(500, 300), EdgeSide.top),
      obstacles: const [source, Rect.fromLTWH(400, 300, 200, 50)],
    );
    expect(corners[1], source.bottomCenter + const Offset(0, 25));
    expect(corners[2].dy, corners[1].dy);
  });

  test("every line is upright or level and keeps off a crowd of cards", () {
    final random = Random(7);
    for (var round = 0; round < 200; round++) {
      final cells = <(int, int)>{};
      while (cells.length < 14) {
        cells.add((random.nextInt(6), random.nextInt(9)));
      }
      final cards = [
        for (final (x, y) in cells) Rect.fromLTWH(x * 250, y * 100, 200, 50),
      ];
      final [from, to, ...] = cards;
      final corners = _router.route(
        from: GraphLineEnd(from.centerRight, EdgeSide.right),
        to: GraphLineEnd(to.centerLeft, EdgeSide.left),
        obstacles: cards,
      );
      for (var i = 1; i < corners.length; i++) {
        final way = corners[i] - corners[i - 1];
        expect(way.dx == 0 || way.dy == 0, isTrue, reason: "$corners");
      }
      for (final card in cards) {
        expect(
          _crosses(corners, card),
          isFalse,
          reason: "round $round: $corners crosses $card",
        );
      }
    }
  });
}

bool _crosses(List<Offset> corners, Rect card) {
  for (var i = 1; i < corners.length; i++) {
    final way = Rect.fromPoints(corners[i - 1], corners[i]);
    if (way.left < card.right &&
        way.right > card.left &&
        way.top < card.bottom &&
        way.bottom > card.top) {
      return true;
    }
  }
  return false;
}
