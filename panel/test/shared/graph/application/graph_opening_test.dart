import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const window = Size(1000, 600);
  Rect shown(Matrix4 view, Rect card) => MatrixUtils.transformRect(view, card);

  test("a canvas that fits opens whole and in the middle", () {
    const cards = [
      Rect.fromLTWH(0, 0, 200, 50),
      Rect.fromLTWH(500, 200, 200, 50),
    ];

    final view = GraphViewportController.opening(cards, window);

    final all = shown(view, cards[0].expandToInclude(cards[1]));
    expect(all.center, offsetMoreOrLessEquals(const Offset(500, 300)));
    expect(all.width, 700);
  });

  test("a larger canvas never opens in the middle of a row, even where more "
      "cards would show", () {
    Rect card(double x, double y) => Rect.fromLTWH(x, y, 200, 50);
    final cards = [
      for (final x in const [0.0, 250.0, 500.0]) card(x, 0),
      card(500, 100),
      for (final y in const [400.0, 700.0])
        for (final x in const [0.0, 250.0, 500.0, 750.0]) card(x, y),
      for (var row = 0; row < 6; row++) card(0, 1400.0 + row * 300),
    ];

    final view = GraphViewportController.opening(cards, window);

    for (final one in cards) {
      final at = shown(view, one);
      if (at.overlaps(Offset.zero & window)) {
        expect(at.top, greaterThanOrEqualTo(0), reason: "$one");
      }
    }
  });

  test("a larger canvas opens on cards that can be read, not on a corner "
      "without any", () {
    // Nothing stands in the top left corner.
    const alone = Rect.fromLTWH(6000, 0, 200, 50);
    const first = [
      Rect.fromLTWH(0, 2000, 200, 50),
      Rect.fromLTWH(250, 2000, 200, 50),
      Rect.fromLTWH(500, 2000, 200, 50),
    ];

    final view = GraphViewportController.opening([alone, ...first], window);

    for (final card in first) {
      final at = shown(view, card);
      expect((Offset.zero & window).contains(at.topLeft), isTrue);
      expect((Offset.zero & window).contains(at.bottomRight), isTrue);
      expect(at.width, greaterThanOrEqualTo(150));
    }
  });

  test("a larger canvas opens where its rows begin, even where more cards "
      "would show further on", () {
    final cards = [
      for (final group in const [0.0, 500.0, 1000.0, 1500.0]) ...[
        for (final x in const [0.0, 250.0]) Rect.fromLTWH(x, group, 200, 50),
        for (final row in const [0.0, 150.0, 300.0])
          for (final x in const [500.0, 750.0, 1000.0, 1250.0])
            Rect.fromLTWH(x, group + row, 200, 50),
      ],
    ];

    final view = GraphViewportController.opening(cards, window);

    expect(shown(view, cards.first).left, greaterThanOrEqualTo(0));
  });

  test("no card opens under what stands in the corner when there is room", () {
    // In the middle of the window the last one would lie under it.
    const cards = [
      Rect.fromLTWH(0, 0, 200, 50),
      Rect.fromLTWH(0, 450, 200, 50),
      Rect.fromLTWH(660, 0, 200, 50),
    ];

    final view = GraphViewportController.opening(cards, window);

    final corner = GraphCorner.of(window, GraphCorner.bar);
    for (final card in cards) {
      final at = shown(view, card);
      expect(at.overlaps(corner), isFalse);
      expect((Offset.zero & window).contains(at.topLeft), isTrue);
      expect((Offset.zero & window).contains(at.bottomRight), isTrue);
    }
  });
}
