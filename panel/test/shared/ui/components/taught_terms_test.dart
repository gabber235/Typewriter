import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const terms = [
    Term(
      about: 1,
      mark: SizedBox.square(dimension: 20),
      label: "Realm",
      meaning: "Keeps your books.",
      detail: "One is enough.",
    ),
    Term(
      about: 2,
      mark: SizedBox.square(dimension: 20),
      label: "Engine",
      meaning: "Plays for your players.",
      detail: "Have many.",
    ),
  ];
  Future<void> show(WidgetTester tester) => tester.showComponent(
    Center(
      child: TaughtTerms(
        terms: terms,
        picture: (_, lit) => Text("picture of $lit"),
      ),
    ),
  );
  Finder picture(int about) => find.text("picture of $about");

  testWidgets("the card stays open from one word to the next", (tester) async {
    await show(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("Realm").first));
    await tester.pumpAndSettle(cardAfter);
    expect(picture(1), findsOneWidget);
    final size = tester.getSize(find.byType(TeachingCard));

    await mouse.moveTo(tester.getCenter(find.text("Engine").first));
    await tester.pump();
    await tester.pump();
    expect(picture(2), findsOneWidget);
    expect(find.byType(TeachingCard), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(TeachingCard)), size);

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(TeachingCard), findsNothing);
  });

  testWidgets("the keyboard teaches the same", (tester) async {
    await show(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(picture(1), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(picture(2), findsOneWidget);
  });

  testWidgets("a touch teaches the same until one elsewhere", (tester) async {
    await show(tester);
    await tester.tap(find.text("Engine").first);
    await tester.pumpAndSettle();
    expect(picture(2), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(TeachingCard), findsNothing);
  });

  testWidgets("a screen reader hears what the card says", (tester) async {
    await show(tester);
    expect(
      find.bySemanticsLabel("Realm: Keeps your books. One is enough."),
      findsOneWidget,
    );
  });
}
