import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<(List<double>, List<double>)> show(
    WidgetTester tester, {
    double unit = 1,
    double maximum = 100,
  }) async {
    final changes = <double>[];
    final ends = <double>[];
    await tester.showComponent(
      HookBuilder(
        builder: (context) {
          final value = useState(maximum / 2);
          return Slider(
            semanticLabel: "Volume",
            value: value.value,
            maximum: maximum,
            typedUnit: unit,
            onChanged: (next) {
              changes.add(next);
              value.value = next;
            },
            onChangeEnd: ends.add,
          );
        },
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    return (changes, ends);
  }

  Future<void> type(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
    for (final key in keys) {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  const one = LogicalKeyboardKey.digit1;
  const five = LogicalKeyboardKey.digit5;

  testWidgets("a slider follows each digit and saves once", (tester) async {
    final (changes, ends) = await show(tester);
    await type(tester, [one, five]);
    expect(changes, [1, 15]);
    expect(ends, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(ends, [15]);

    await type(tester, [five]);
    expect(changes.last, 5, reason: "a pause begins a new number");
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets("a typed number counts in what the slider shows", (tester) async {
    final (changes, _) = await show(tester, unit: 0.01, maximum: 1);
    await type(tester, [one, five, LogicalKeyboardKey.enter]);
    expect(changes.last, closeTo(0.15, 1e-9));
  });

  testWidgets("Backspace takes a digit back and Escape the number", (
    tester,
  ) async {
    final (changes, _) = await show(tester);
    await type(tester, [one, five, LogicalKeyboardKey.backspace]);
    expect(changes.last, 1);
    await type(tester, [LogicalKeyboardKey.escape]);
    expect(changes.last, 50);
  });
}
