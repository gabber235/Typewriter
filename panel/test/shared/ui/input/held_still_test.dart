import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("only what is held still long enough counts, and once", (
    tester,
  ) async {
    final full = <String>[];
    final held = HeldStill<String>(vsync: tester, onFull: full.add);
    Future<void> pass(int milliseconds) async {
      for (var gone = 0; gone < milliseconds; gone += 20) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    held.over("one");
    await pass(900);
    expect(held.filling.value, greaterThan(0));
    held.over("one", const Offset(30, 0));
    await pass(300);
    expect(held.filling.value, 0);
    held.over("two", const Offset(30, 0));
    await pass(300);
    // A hand trembles.
    held.over("two", const Offset(33, 2));
    await pass(800);
    held.over("two", const Offset(31, 1));
    await pass(1500);
    expect(full, ["two"]);
    held.dispose();
  });

  testWidgets("reduced motion leaves as much time to go on", (tester) async {
    tester.reduceMotion();
    final full = <String>[];
    final held = HeldStill<String>(vsync: tester, onFull: full.add)
      ..over("one");
    await tester.pump(HeldStill.rests);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 580));
    expect(full, isEmpty);
    await tester.pump(const Duration(milliseconds: 40));
    expect(full, ["one"]);
    held.dispose();
  });
}
