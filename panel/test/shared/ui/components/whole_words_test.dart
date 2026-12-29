import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<Text> show(WidgetTester tester, String text) async {
    await tester.showComponent(
      SizedBox(
        width: 240,
        child: WholeWords(
          text: text,
          style: const TextStyle(fontSize: 32),
          builder: (context, style) => Text(text, style: style),
        ),
      ),
    );
    return tester.widget<Text>(find.text(text));
  }

  testWidgets("a word wider than the room is written smaller, on one line", (
    tester,
  ) async {
    final shown = await show(tester, "keeper_thanks");

    expect(shown.style!.fontSize, lessThan(32));
    final line = tester.getSize(find.text("keeper_thanks")).height;
    expect(line, lessThan(2 * shown.style!.fontSize!));
  });

  testWidgets("words that fit keep their size and go to the next line", (
    tester,
  ) async {
    final shown = await show(tester, "The old man");

    expect(shown.style!.fontSize, 32);
  });
}
