import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a screen reader hears the whole text while it is typed", (
    tester,
  ) async {
    await tester.mountComponent(const Center(child: TypedText("Connecting")));
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.bySemanticsLabel("Connecting"), findsOne);
    expect(tester.getSize(find.byType(TypedText)).width, greaterThan(20));
  });

  testWidgets("the letters have their place before they are typed", (
    tester,
  ) async {
    await tester.mountComponent(const Center(child: TypedText("Connecting")));
    final before = tester.getRect(find.byType(TypedText));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.getRect(find.byType(TypedText)), before);
  });

  testWidgets("a wave runs through the text once it is typed", (tester) async {
    await tester.mountComponent(
      const Center(child: TypedText("Connecting")),
      motion: true,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 30));

    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets("text that is only told stands still once it is typed", (
    tester,
  ) async {
    await tester.mountComponent(
      const Center(child: TypedText.told("Good morning")),
      motion: true,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();

    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets("another text is typed once the one before is erased", (
    tester,
  ) async {
    final text = ValueNotifier("Good morning");
    addTearDown(text.dispose);
    await tester.mountComponent(
      Center(
        child: ValueListenableBuilder(
          valueListenable: text,
          builder: (context, text, _) => TypedText.told(text),
        ),
      ),
      motion: true,
    );
    String shown() => tester
        .widget<Text>(
          find.descendant(
            of: find.byType(TypedText),
            matching: find.byType(Text),
          ),
        )
        .data!;
    await tester.pumpAndSettle();

    text.value = "Welcome";
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(shown(), "Good morning");
    expect(find.bySemanticsLabel("Welcome"), findsOne);
    await tester.pumpAndSettle();

    expect(shown(), "Welcome");
  });

  testWidgets("the text stands still with reduced motion", (tester) async {
    tester.reduceMotion();
    await tester.mountComponent(const Center(child: TypedText("Connecting")));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.hasRunningAnimations, isFalse);
  });
}
