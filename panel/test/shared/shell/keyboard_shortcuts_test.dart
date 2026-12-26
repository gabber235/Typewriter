import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets(
    "the overview shows every command, and pressing one explains it",
    (tester) async {
      final panel = await tester.pumpPanel(
        const [],
        at: const PanelLocation.component(KeyboardShortcutsDialog()),
      );

      for (final command in allCommands) {
        expect(find.text(command.label), findsWidgets, reason: command.id);
        expect(
          find.text(command.description),
          findsNothing,
          reason: command.id,
        );
      }

      // The first command has the focus when the overview opens.
      final first = allCommands.first;
      await panel.press(LogicalKeyboardKey.enter);
      expect(find.text(first.description), findsOneWidget);
      await panel.press(LogicalKeyboardKey.enter);
      expect(find.text(first.description), findsNothing);
    },
  );

  testWidgets("the user menu opens the overview and Escape closes it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
    ], at: PanelLocation.component(const UserMenu()));

    await panel.tapOn(find.byType(UserMenu));
    await panel.tapOn(find.text("Keyboard shortcuts"));
    expect(panel.shows(NavigationCommands.group.label), isTrue);

    await panel.press(LogicalKeyboardKey.escape);
    expect(panel.shows(NavigationCommands.group.label), isFalse);
  });

  testWidgets("the question mark opens the overview, but not while typing", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada, organization: acme)]);

    Future<void> pressQuestionMark() async {
      await tester.sendKeyEvent(
        LogicalKeyboardKey.question,
        physicalKey: PhysicalKeyboardKey.slash,
        // Android, the default, has no question mark key to simulate.
        platform: "macos",
      );
      await panel.settle();
    }

    await panel.enterMode(const InsertMode());
    await pressQuestionMark();
    expect(panel.shows(NavigationCommands.group.label), isFalse);

    await panel.enterMode(const NormalMode());
    await pressQuestionMark();
    expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);

    await pressQuestionMark();
    expect(
      find.byType(KeyboardShortcutsDialog),
      findsNothing,
      reason: "The same key closes it instead of opening a second one",
    );
  });
}
