import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _left = TraversalDirection.left;
const _right = TraversalDirection.right;
const _up = TraversalDirection.up;
const _down = TraversalDirection.down;

void main() {
  /// Checks where each move in [moves] ends in the layout of [boxes].
  void layout(
    String name,
    Map<String, Rect> boxes,
    Map<(String, TraversalDirection), String?> moves,
  ) {
    group(name, () {
      for (final MapEntry(key: (from, direction), value: to) in moves.entries) {
        test("${direction.name} from $from is ${to ?? "nothing"}", () {
          final others = {...boxes}..remove(from);
          expect(nearestInDirection(boxes[from]!, others, direction), to);
          // The order the boxes come in never matters.
          final turned = Map.fromEntries(others.entries.toList().reversed);
          expect(nearestInDirection(boxes[from]!, turned, direction), to);
        });
      }
    });
  }

  layout(
    "uneven sizes",
    const {
      "wide": Rect.fromLTWH(0, 0, 600, 40),
      "small": Rect.fromLTWH(0, 61, 80, 20),
      "tall": Rect.fromLTWH(100, 60, 200, 200),
      "far": Rect.fromLTWH(320, 63, 280, 30),
      "short": Rect.fromLTWH(0, 100, 60, 20),
    },
    const {
      // One pixel lower or higher is still the same row.
      ("wide", _down): "tall",
      ("small", _up): "wide",
      ("small", _right): "tall",
      ("small", _down): "short",
      ("tall", _left): "short",
      ("tall", _right): "far",
      ("far", _left): "tall",
      // Aside, but the only one below it.
      ("far", _down): "short",
      ("short", _right): "tall",
      ("short", _down): null,
    },
  );

  layout(
    "a column lined up on the left",
    const {
      "button": Rect.fromLTWH(0, 0, 80, 30),
      "card": Rect.fromLTWH(0, 40, 600, 100),
      "note": Rect.fromLTWH(20, 150, 300, 30),
    },
    const {
      // The card reaches further right, but it lies below.
      ("button", _right): null,
      ("button", _left): null,
      ("button", _down): "card",
      ("card", _right): null,
      ("card", _left): null,
      ("card", _down): "note",
      ("note", _up): "card",
      ("note", _down): null,
    },
  );

  layout(
    "wrapped rows",
    const {
      "a1": Rect.fromLTWH(0, 0, 100, 30),
      "a2": Rect.fromLTWH(110, 0, 100, 30),
      "a3": Rect.fromLTWH(220, 0, 60, 30),
      "b1": Rect.fromLTWH(0, 40, 90, 30),
      "c1": Rect.fromLTWH(0, 80, 140, 30),
      "c2": Rect.fromLTWH(150, 80, 100, 30),
      "c3": Rect.fromLTWH(290, 80, 40, 30),
    },
    const {
      ("a1", _right): "a2",
      ("a3", _left): "a2",
      // Straight ahead wins from what is nearer but aside.
      ("a3", _down): "c2",
      ("a1", _down): "b1",
      // Nothing is straight ahead, so the nearest row has it, and in it the
      // nearest one.
      ("b1", _right): "a2",
      ("a3", _right): "c3",
      ("c3", _up): "b1",
      ("c3", _right): null,
      ("c1", _left): null,
    },
  );

  layout(
    "a stack of cards beside a tall one",
    const {
      "wide": Rect.fromLTWH(0, 0, 600, 40),
      "tall": Rect.fromLTWH(0, 60, 260, 400),
      "upper": Rect.fromLTWH(320, 60, 180, 40),
      "lower": Rect.fromLTWH(290, 120, 310, 40),
    },
    const {
      // The lower card is better in front, but the upper one is in between.
      ("wide", _down): "upper",
      ("lower", _up): "upper",
      ("lower", _left): "tall",
      ("tall", _right): "lower",
    },
  );

  layout(
    "things that overlap",
    const {
      "first": Rect.fromLTWH(0, 0, 100, 40),
      "over its edge": Rect.fromLTWH(96, 0, 100, 40),
      "over its bottom": Rect.fromLTWH(20, 38, 100, 40),
      "around all": Rect.fromLTWH(-10, -10, 400, 200),
    },
    const {
      ("first", _right): "over its edge",
      ("first", _down): "over its bottom",
      ("over its edge", _left): "first",
      ("over its bottom", _up): "first",
      ("around all", _right): null,
      ("around all", _down): null,
      ("first", _left): null,
    },
  );

  test("two that lie equally near give the first one a person reads", () {
    const from = Rect.fromLTWH(0, 40, 20, 20);
    const boxes = {
      "lower": Rect.fromLTWH(40, 60, 20, 20),
      "upper": Rect.fromLTWH(40, 20, 20, 20),
    };
    expect(nearestInDirection(from, boxes, _right), "upper");
  });
}
