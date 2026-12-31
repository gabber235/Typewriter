import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  bool shown(WidgetTester tester) =>
      tester.widget<InkedText>(find.byType(InkedText)).shown;

  testWidgets("a hidden text shows on a press or a key, and covers itself "
      "after a while", (tester) async {
    final panel = await tester.showComponent(
      const HiddenText("q7Lm2xKe9Rz4", what: "join code"),
    );
    expect(find.bySemanticsLabel("join code, hidden"), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp("q7Lm2xKe9Rz4")), findsNothing);

    await tester.tap(find.byType(HiddenText));
    await panel.settle();
    expect(find.bySemanticsLabel("join code q7Lm2xKe9Rz4, shown"), findsOne);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();
    expect(shown(tester), isFalse);

    await tester.tap(find.byType(HiddenText));
    await tester.pump();
    await tester.pump(const Duration(seconds: 31));
    await panel.settle();
    expect(shown(tester), isFalse);
  });

  testWidgets("showing a text moves nothing", (tester) async {
    final panel = await tester.showComponent(
      const HiddenText("q7Lm2xKe9Rz4", what: "join code"),
      motion: true,
    );
    final before = tester.getSize(find.byType(HiddenText));
    await tester.tap(find.byType(HiddenText));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(find.byType(HiddenText)), before);
    await panel.settle();
    expect(tester.getSize(find.byType(HiddenText)), before);
  });
}
