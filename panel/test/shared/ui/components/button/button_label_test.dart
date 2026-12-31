import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a label of a few letters always shows some while it changes", (
    tester,
  ) async {
    final text = ValueNotifier("1:00");
    addTearDown(text.dispose);
    final panel = await tester.showComponent(
      ValueListenableBuilder(
        valueListenable: text,
        builder: (_, text, _) => ButtonLabel(
          text: text,
          style: const TextStyle(fontSize: 14),
          rippling: false,
        ),
      ),
      motion: true,
    );

    await panel.settle();
    text.value = "59s";
    for (var frame = 0; frame < 24; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final letters = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(ButtonLabel),
              matching: find.byType(Text),
            ),
          )
          .map((letter) => letter.data)
          .join();
      expect(letters.length, greaterThanOrEqualTo(3), reason: "frame $frame");
    }
    await panel.settle();
    expect(find.text("59s"), findsOneWidget);
  });

  testWidgets("a label nobody could read yet is not erased letter by letter", (
    tester,
  ) async {
    final text = ValueNotifier<String?>(null);
    addTearDown(text.dispose);
    await tester.showComponent(
      ValueListenableBuilder(
        valueListenable: text,
        builder: (_, text, _) => text == null
            ? const SizedBox()
            : ButtonLabel(
                text: text,
                style: const TextStyle(fontSize: 14),
                rippling: false,
              ),
      ),
      motion: true,
    );

    text.value = "Looking who is online";
    await tester.pump();
    text.value = "Nobody is online";
    await tester.pump();
    expect(find.text("Nobody is online"), findsOneWidget);
  });
}
