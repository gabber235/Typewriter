import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  late PanelDriver panel;
  late Notices notices;

  Future<void> open(WidgetTester tester) async {
    panel = await tester.showComponent(
      Builder(
        builder: (context) {
          notices = Notices.of(context);
          return const SizedBox.shrink();
        },
      ),
    );
  }

  testWidgets("only the last thing done can be undone", (tester) async {
    await open(tester);
    final undone = <String>[];
    void offer(String name) =>
        notices.done("Filled $name", undo: () => undone.add(name));

    offer("spot");
    await panel.settle();
    notices.problem("The player left");
    offer("item");
    offer("title");
    await panel.settle();

    expect(find.text("The player left"), findsOneWidget);
    expect(find.text("Filled spot"), findsNothing);
    expect(find.text("Filled item"), findsNothing);
    await tester.tap(find.text("Undo"));
    await panel.settle();
    expect(undone, ["title"]);
    expect(find.text("Filled title"), findsNothing);
    expect(find.text("The player left"), findsOneWidget);
  });

  testWidgets("telling the same again shows it once, and the oldest makes "
      "room for a fourth", (tester) async {
    await open(tester);
    notices
      ..problem("One")
      ..problem("Two")
      ..problem("Two")
      ..problem("Three");
    await panel.settle();
    expect(find.text("One"), findsOneWidget);
    expect(find.text("Two"), findsOneWidget);

    notices.problem("Four");
    await panel.settle();
    expect(find.text("One"), findsNothing);
    for (final left in ["Two", "Three", "Four"]) {
      expect(find.text(left), findsOneWidget);
    }
  });

  testWidgets("a notice leaves by itself, but never while a person points at "
      "it", (tester) async {
    await open(tester);
    notices.done("Join code copied");
    await panel.settle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: tester.getCenter(find.text("Join code copied")),
    );
    await panel.settle();
    await tester.pump(const Duration(seconds: 30));
    await panel.settle();
    expect(find.text("Join code copied"), findsOneWidget);

    await mouse.moveTo(Offset.zero);
    await panel.settle();
    await tester.pump(const Duration(seconds: 10));
    await panel.settle();
    expect(find.text("Join code copied"), findsNothing);
  });

  testWidgets("a notice goes away when dismissed or swiped down", (
    tester,
  ) async {
    await open(tester);
    notices.problem("The Realm is away");
    await panel.settle();
    await tester.tap(find.bySemanticsLabel("Dismiss"));
    await panel.settle();
    expect(find.text("The Realm is away"), findsNothing);

    notices.problem("The player left");
    await panel.settle();
    await tester.drag(find.text("The player left"), const Offset(0, 60));
    await panel.settle();
    expect(find.text("The player left"), findsNothing);
  });
}
