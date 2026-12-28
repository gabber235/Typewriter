import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<PanelDriver> overview(WidgetTester tester, {Size? size}) =>
      tester.pumpPanel([
        if (size != null) window(size),
      ], at: const PanelLocation.component(KeyboardShortcutsDialog()));

  Finder row(Command command) => find.byWidgetPredicate(
    (widget) => widget is CommandRow && widget.command == command,
  );

  testWidgets("the overview explains every command, one group at a time", (
    tester,
  ) async {
    final panel = await overview(tester);

    for (final group in commandGroups) {
      await panel.tapOn(
        find.byWidgetPredicate(
          (widget) => widget is NavigationRow && widget.label == group.label,
        ),
      );
      final explained = <Command>{};
      while (true) {
        final before = explained.length;
        for (final row in tester.widgetList<CommandRow>(
          find.byType(CommandRow),
        )) {
          explained.add(row.command);
          expect(find.text(row.command.description), findsWidgets);
        }
        if (explained.length == before) break;
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await panel.settle();
      }
      expect(explained, group.commands.toSet());
    }
  });

  testWidgets("searching looks through every group, by name and by key", (
    tester,
  ) async {
    final panel = await overview(tester);
    expect(row(ItemCommands.create), findsNothing);

    // The search has the keyboard at once.
    await tester.enterText(find.byType(TextField), "new item");
    await panel.settle();
    expect(row(ItemCommands.create), findsOneWidget);
    expect(row(GeneralCommands.search), findsNothing);

    await tester.enterText(find.byType(TextField), "escape");
    await panel.settle();
    expect(row(NavigationCommands.dismiss), findsOneWidget);

    await tester.enterText(find.byType(TextField), "no such thing");
    await panel.settle();
    expect(panel.shows("Nothing matches “no such thing”"), isTrue);

    await panel.tapOn(find.text(BoardCommands.group.label));
    expect(row(BoardCommands.move), findsOneWidget);
    expect(row(ItemCommands.create), findsNothing);
  });

  testWidgets("a phone shows all groups below each other", (tester) async {
    await overview(tester, size: const Size(390, 844));
    expect(find.byType(NavigationRow), findsNothing);
    expect(row(GeneralCommands.search), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the help menu opens the overview and Escape closes it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
    ], at: PanelLocation.component(const HelpMenu()));

    await panel.tapOn(find.byType(HelpMenu));
    await panel.tapOn(find.text("Keyboard shortcuts"));
    expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);

    await panel.press(LogicalKeyboardKey.escape);
    expect(find.byType(KeyboardShortcutsDialog), findsNothing);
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
    expect(find.byType(KeyboardShortcutsDialog), findsNothing);

    await panel.enterMode(const NormalMode());
    await pressQuestionMark();
    expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);

    await panel.tapOn(find.text(BoardCommands.group.label));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await pressQuestionMark();
    expect(
      find.byType(KeyboardShortcutsDialog),
      findsNothing,
      reason: "The same key closes it instead of opening a second one",
    );
  });

  group("changing a key", () {
    Future<PanelDriver> open(WidgetTester tester, Command command) async {
      // A key that waits waves for as long as it does.
      tester.reduceMotion();
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Center(child: SizedBox(width: 640, child: CommandRow(command))),
        ),
      );
      return panel;
    }

    testWidgets("a free key works at once and is kept on the device", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.byTooltip("Change N"));
      expect(panel.shows("Press a key"), isTrue);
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

      await panel.tapOn(find.byTooltip("Add a key"));
      await panel.press(LogicalKeyboardKey.keyD);
      expect(panel.shows("Delete uses this key. It keeps"), isTrue);
      expect(bindings().custom, isEmpty);

      await panel.press(LogicalKeyboardKey.escape);
      expect(bindings().custom, isEmpty);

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
      await panel.tapOn(find.byTooltip("Add a key"));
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
      await panel.tapOn(find.byTooltip("Add a key"));

      await panel.press(LogicalKeyboardKey.tab);

      expect(panel.shows("Press a key"), isFalse);
      expect(
        Focus.of(tester.element(find.byTooltip("Add a key"))).hasFocus,
        isFalse,
      );
    });

    testWidgets("a refused key says why and waits for another", (tester) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.byTooltip("Add a key"));
      await panel.press(LogicalKeyboardKey.enter);
      expect(
        panel.shows("Activate needs this key, and it always stays the same."),
        isTrue,
      );

      await panel.press(LogicalKeyboardKey.keyG);
      expect(find.byTooltip("Change G"), findsOneWidget);
    });

    testWidgets("a command can have no key, and gets its defaults back", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.byTooltip("Change N"));
      await panel.tapOn(find.byTooltip("Remove N"));
      expect(panel.shows("Add a key"), isTrue);

      await panel.tapOn(find.byTooltip("Back to the default keys"));
      expect(panel.container.read(keyBindingsProvider).custom, isEmpty);
      expect(find.byTooltip("Change N"), findsOneWidget);
    });

    testWidgets("pressing somewhere else stops waiting", (tester) async {
      final panel = await open(tester, ItemCommands.create);
      await panel.tapOn(find.byTooltip("Change N"));

      await tester.tapAt(const Offset(4, 4));
      await panel.settle();

      expect(panel.shows("Press a key"), isFalse);
      expect(find.byTooltip("Change N"), findsOneWidget);
    });

    testWidgets("a key that always stays the same offers no change", (
      tester,
    ) async {
      await open(tester, ItemCommands.activate);

      expect(find.byTooltip("This key always stays the same."), findsWidgets);
      expect(find.byTooltip("Add a key"), findsNothing);
    });

    testWidgets("resetting all keys takes a hold", (tester) async {
      final panel = await overview(tester);
      final bindings = panel.container.read(keyBindingsProvider);
      panel.container
          .read(customKeysProvider.notifier)
          .use(
            bindings.without(
              ItemCommands.create,
              const KeyChord(LogicalKeyboardKey.keyN),
            ),
          );
      await panel.settle();

      await tester.hold(find.text("Reset all keys"), weight: HoldWeight.light);
      await panel.settle();
      expect(panel.container.read(keyBindingsProvider).custom, isEmpty);
    });
  });
}
