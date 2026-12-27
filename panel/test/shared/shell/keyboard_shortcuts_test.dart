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

  group("changing a key", () {
    Future<PanelDriver> open(WidgetTester tester, Command command) async {
      final panel = await tester.pumpPanel(
        const [],
        at: const PanelLocation.component(KeyboardShortcutsDialog()),
      );
      await tester.ensureVisible(find.text(command.label).first);
      await panel.tapOn(find.text(command.label).first);
      return panel;
    }

    testWidgets("a free key works at once and is kept on the device", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.byTooltip("Change N"));
      expect(panel.shows("Press the new key"), isTrue);
      await panel.press(LogicalKeyboardKey.keyG);

      const g = [KeyChord(LogicalKeyboardKey.keyG)];
      final bindings = panel.container.read(keyBindingsProvider);
      expect(bindings.chordsOf(ItemCommands.create), g);
      expect(
        panel.world.deviceStorage.items[CustomKeys.storageKey],
        jsonEncode({"create": g}),
      );
      expect(find.byTooltip("Change G"), findsOneWidget);
    });

    testWidgets("a taken key asks before it is taken over", (tester) async {
      final panel = await open(tester, ItemCommands.create);
      KeyBindings bindings() => panel.container.read(keyBindingsProvider);
      const d = KeyChord(LogicalKeyboardKey.keyD);

      await panel.tapOn(find.text("Add key"));
      await panel.press(LogicalKeyboardKey.keyD);
      expect(panel.shows("Delete uses this key now. It keeps"), isTrue);
      expect(bindings().custom, isEmpty);

      await panel.press(LogicalKeyboardKey.escape);
      expect(bindings().custom, isEmpty);
      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);

      // The focus is back on the button, so Enter starts again.
      await panel.press(LogicalKeyboardKey.enter);
      await panel.press(LogicalKeyboardKey.keyD);
      await panel.press(LogicalKeyboardKey.enter);

      expect(bindings().chordsOf(ItemCommands.create), contains(d));
      expect(bindings().chordsOf(ItemCommands.delete), hasLength(3));
    });

    testWidgets("accepting keeps what changed while the question was open", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);
      const e = KeyChord(LogicalKeyboardKey.keyE);
      await panel.tapOn(find.text("Add key"));
      await panel.press(LogicalKeyboardKey.keyD);

      final other = panel.container
          .read(keyBindingsProvider)
          .without(ItemCommands.showDetails, e);
      panel.container.read(customKeysProvider.notifier).use(other);
      await panel.settle();
      await panel.press(LogicalKeyboardKey.enter);

      final bindings = panel.container.read(keyBindingsProvider);
      expect(bindings.chordsOf(ItemCommands.create), hasLength(2));
      expect(bindings.chordsOf(ItemCommands.showDetails), isEmpty);
    });

    testWidgets("Tab leaves the listener and keeps its new place", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);
      await panel.tapOn(find.text("Add key"));

      await panel.press(LogicalKeyboardKey.tab);

      expect(panel.shows("Press the new key"), isFalse);
      expect(Focus.of(tester.element(find.text("Add key"))).hasFocus, isFalse);
    });

    testWidgets("a refused key says why and waits for another", (tester) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.text("Add key"));
      await panel.press(LogicalKeyboardKey.enter);
      expect(
        panel.shows("Activate needs this key, and it always stays the same."),
        isTrue,
      );

      await panel.press(LogicalKeyboardKey.keyG);
      expect(find.byTooltip("Change G"), findsOneWidget);
    });

    testWidgets("a command can have no key, and resetting all brings it back", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.byTooltip("Remove N"));
      expect(panel.shows("No key"), isTrue);

      await tester.hold(find.text("Reset all keys"), weight: HoldWeight.light);
      await panel.settle();
      expect(panel.container.read(keyBindingsProvider).custom, isEmpty);
      expect(panel.shows("No key"), isFalse);
    });

    testWidgets("a key that always stays the same offers no change", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.activate);

      expect(panel.shows("This key always stays the same."), isTrue);
      expect(find.text("Add key"), findsNothing);
    });
  });
}
