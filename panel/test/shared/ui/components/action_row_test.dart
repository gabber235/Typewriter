import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets(
    "an action in the row shows progress until it finishes and runs once",
    (tester) async {
      final finish = Completer<void>();
      var runs = 0;
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ActionSurface([
            numberedAction(
              0,
              onInvoke: (_) {
                runs++;
                return finish.future;
              },
            ),
          ]),
        ),
      );

      await tester.tap(find.text("Action 0"));
      await tester.pump();

      // The spinner's label joins the action's own in what the user hears.
      expect(find.bySemanticsLabel(RegExp("Loading")), findsOneWidget);

      await tester.tap(find.text("Action 0"), warnIfMissed: false);
      await tester.pump();
      finish.complete();
      await panel.settle();

      expect(find.bySemanticsLabel(RegExp("Loading")), findsNothing);
      expect(runs, 1);
    },
  );

  testWidgets("an action in the row is heard as a button the user can tap", (
    tester,
  ) async {
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ActionSurface([numberedAction(0, onInvoke: (_) {})]),
      ),
    );

    // The chip also reads out its shortcut key after its label.
    final chip = find.semantics
        .byPredicate(
          (node) => node.isButton && node.spoken.startsWith("Action 0"),
        )
        .evaluate()
        .single;

    expect(chip.isTappable, isTrue);
  });

  group("the row", () {
    ActionShortcut offers(Command command, String label, {int priority = 0}) =>
        ActionShortcut(
          command: command,
          label: label,
          priority: priority,
          onInvoke: (_) {},
        );

    /// A page around a focused item, each with its actions.
    Future<void> show(WidgetTester tester, {double width = 1000}) =>
        tester.pumpPanel(
          const [],
          at: PanelLocation.component(
            ManagedActionSet(
              shortcuts: [
                offers(GeneralCommands.search, "Search", priority: -12),
                offers(GeneralCommands.showShortcuts, "All", priority: -11),
                offers(ItemCommands.create, "New book", priority: 100),
                offers(ItemCommands.copy, "Copy selection", priority: 100),
                offers(BoardCommands.moveItems, "Move", priority: 100),
              ],
              child: ActionSurface([
                offers(ItemCommands.showDetails, "Details"),
              ], rowWidth: width),
            ),
          ),
        );

    testWidgets("puts what is closest to the user furthest to the right", (
      tester,
    ) async {
      await show(tester);

      final places = [
        for (final label in ["Search", "New book", "Copy selection", "Details"])
          tester.getRect(find.text(label)).left,
      ];
      expect(places, [...places]..sort());
      final row = tester.getRect(find.byType(ActionRow));
      expect(places.first - row.left, lessThan(80));
      // The key of the last action closes the row.
      expect(row.right - tester.getRect(find.text("E")).right, lessThan(80));
    });

    testWidgets("leaves out the furthest first, but never the way to all", (
      tester,
    ) async {
      await show(tester, width: 400);

      expect(find.text("All").hitTestable(), findsOneWidget);

      expect(find.text("Search").hitTestable(), findsNothing);
      expect(find.text("New book").hitTestable(), findsNothing);
      expect(find.text("Details").hitTestable(), findsOneWidget);
    });

    testWidgets("keeps back what another mode offers", (tester) async {
      await show(tester);

      expect(find.text("Move"), findsNothing);
    });
  });
}
