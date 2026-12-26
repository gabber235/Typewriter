import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  late PanelDriver panel;
  late SnackBars bars;

  Future<void> open(WidgetTester tester) async {
    panel = await tester.showComponent(
      Builder(
        builder: (context) {
          bars = SnackBars.of(context);
          return const SizedBox.shrink();
        },
      ),
    );
  }

  testWidgets("only the last thing done can be undone", (tester) async {
    await open(tester);
    final undone = <String>[];
    void offer(String name) =>
        bars.showUndoable("Filled $name", undo: () => undone.add(name));

    offer("spot");
    await panel.settle();
    // Two at once: the first of them never gets its turn.
    offer("item");
    offer("title");
    await panel.settle();

    expect(find.text("Filled title"), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, "Undo"));
    await panel.settle();
    expect(undone, ["title"]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets("an error after something done is shown in its turn", (
    tester,
  ) async {
    await open(tester);
    bars.showUndoable("Filled spot", undo: () {});
    await panel.settle();
    bars.showError("The player left");

    await panel.eventually(
      () => expect(find.text("The player left"), findsOneWidget),
      timeout: const Duration(seconds: 10),
    );
    expect(find.text("Filled spot"), findsNothing);
  });

  testWidgets("a newer offer replaces the earlier ones and no other message", (
    tester,
  ) async {
    await open(tester);
    final undone = <String>[];
    void offer(String name) =>
        bars.showUndoable("Filled $name", undo: () => undone.add(name));
    Future<void> shows(String message) => panel.eventually(
      () => expect(find.text(message), findsOneWidget),
      timeout: const Duration(seconds: 10),
    );

    offer("spot");
    await panel.settle();
    bars.showError("The Realm is away");
    offer("item");
    bars.showError("The player left");
    offer("title");

    await shows("The Realm is away");
    expect(find.text("Filled spot"), findsNothing);
    await shows("Filled title");
    await panel.settle();
    await tester.tap(find.widgetWithText(SnackBarAction, "Undo"));
    expect(undone, ["title"]);
    await shows("The player left");

    offer("late");
    await shows("Filled late");
  });
}
