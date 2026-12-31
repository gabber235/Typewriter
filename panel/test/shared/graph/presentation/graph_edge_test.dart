import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// What the canvas does while a person holds a card at its edge.
void main() {
  Future<(PanelDriver, TestGesture, Rect)> hold(WidgetTester tester) async {
    final (:panel, moves: _, resizes: _) = await tester.pumpCommittingGraph([
      graphNode("held", x: 5, y: 5, body: const DraggableGraphNode("held")),
      graphNode("other", x: 7, y: 6),
    ], motion: true);
    final gesture = await panel.graph.grab("held");
    await gesture.moveBy(const Offset(0, 25));
    await tester.pump();
    return (panel, gesture, tester.getRect(find.byType(Graph)));
  }

  Future<void> wait(WidgetTester tester, int milliseconds) async {
    for (var passed = 0; passed < milliseconds; passed += 20) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets("a card held at any edge scrolls, as fast on every side", (
    tester,
  ) async {
    final (panel, gesture, canvas) = await hold(tester);
    Offset at() => panel.graph.rectOf("other").topLeft;
    final gone = <double>[];
    // The left and the bottom lie under the map and the bar in the corner.
    for (final edge in [
      canvas.topCenter + const Offset(0, 12),
      canvas.bottomLeft + const Offset(60, -12),
      canvas.bottomLeft + const Offset(12, -100),
      canvas.centerRight - const Offset(12, 0),
    ]) {
      await gesture.moveTo(canvas.center);
      await wait(tester, 100);
      final before = at();
      await gesture.moveTo(edge);
      await wait(tester, 1000);
      gone.add((at() - before).distance);
    }
    expect(gone.min, greaterThan(100));
    expect(gone.max - gone.min, lessThan(20));
    await gesture.up();
    await panel.settle();
  });

  testWidgets("a card on its way out does not scroll", (tester) async {
    final (panel, gesture, canvas) = await hold(tester);
    final before = panel.graph.rectOf("other");
    await gesture.moveTo(canvas.topCenter + const Offset(0, 12));
    await wait(tester, 200);
    expect(panel.graph.rectOf("other"), before);
    await gesture.up();
    await panel.settle();
  });

  testWidgets("a card that leaves takes the view back to where it was", (
    tester,
  ) async {
    final (panel, gesture, canvas) = await hold(tester);
    final before = panel.graph.rectOf("other");
    await gesture.moveTo(canvas.topCenter + const Offset(0, 12));
    await wait(tester, 1000);
    expect(panel.graph.rectOf("other").top, greaterThan(before.top + 100));

    await gesture.moveTo(canvas.topCenter - const Offset(0, 20));
    await wait(tester, 600);
    expect(
      panel.graph.rectOf("other"),
      rectMoreOrLessEquals(before, epsilon: 0.5),
    );

    // Coming back starts anew.
    await gesture.moveTo(canvas.topCenter + const Offset(0, 12));
    await wait(tester, 200);
    expect(
      panel.graph.rectOf("other"),
      rectMoreOrLessEquals(before, epsilon: 0.5),
    );
    await gesture.up();
    await panel.settle();
  });
}
