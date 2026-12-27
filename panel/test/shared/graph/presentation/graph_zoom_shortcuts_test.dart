import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("equal zooms in", (tester) async {
    final panel = await tester.pumpFocusedNode("Node");
    expect(panel.graph.rectOf("Node").width / 100, closeTo(1, 1e-6));

    await panel.press(LogicalKeyboardKey.equal);

    expect(panel.graph.rectOf("Node").width / 100, greaterThan(1));
  });

  testWidgets("minus zooms out", (tester) async {
    final panel = await tester.pumpFocusedNode("Node");

    await panel.press(LogicalKeyboardKey.minus);

    expect(panel.graph.rectOf("Node").width / 100, lessThan(1));
  });

  testWidgets("digit 0 resets the zoom", (tester) async {
    final panel = await tester.pumpFocusedNode("Node");
    await panel.press(LogicalKeyboardKey.equal);
    expect(panel.graph.rectOf("Node").width / 100, greaterThan(1));

    await panel.press(LogicalKeyboardKey.digit0);

    expect(panel.graph.rectOf("Node").width / 100, closeTo(1, 1e-6));
  });

  for (final (name, key, limit) in [
    ("minus", LogicalKeyboardKey.minus, Graph.kGraphMinScale),
    ("equal", LogicalKeyboardKey.equal, Graph.kGraphMaxScale),
  ]) {
    testWidgets("$name zooms as far as pinching does", (tester) async {
      final panel = await tester.pumpFocusedNode("Node");

      for (var press = 0; press < 30; press++) {
        await panel.press(key);
      }

      expect(panel.graph.rectOf("Node").width / 100, closeTo(limit, 1e-6));
    });
  }

  testWidgets("minus zooms out further after pinching far out", (tester) async {
    final panel = await tester.pumpFocusedNode("Node");
    double scale() => panel.graph.rectOf("Node").width / 100;
    await panel.graph.pinch(spread: 440, step: -8, done: () => scale() < 0.4);
    final pinched = scale();
    expect(pinched, lessThan(0.4));

    await panel.press(LogicalKeyboardKey.minus);

    expect(scale(), closeTo(pinched / 1.1, 1e-3));
  });
}
