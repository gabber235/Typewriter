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

  Finder groupOf(Command command) => find.byWidgetPredicate(
    (widget) =>
        widget is NavigationRow &&
        widget.label ==
            commandGroups
                .firstWhere((it) => it.commands.contains(command))
                .title,
  );

  testWidgets("the overview explains every command, one group at a time", (
    tester,
  ) async {
    final panel = await overview(tester);

    for (final group in commandGroups) {
      await panel.tapOn(
        find.byWidgetPredicate(
          (widget) => widget is NavigationRow && widget.label == group.title,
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
    await tester.enterText(find.byType(TextField), ItemCommands.create.label);
    await panel.settle();
    expect(row(ItemCommands.create), findsOneWidget);
    expect(row(GeneralCommands.search), findsNothing);

    await tester.enterText(find.byType(TextField), "escape");
    await panel.settle();
    expect(row(NavigationCommands.dismiss), findsOneWidget);

    await tester.enterText(find.byType(TextField), "no such thing");
    await panel.settle();
    expect(
      panel.shows(
        "No shortcuts match “no such thing”. Try another action or key.",
      ),
      isTrue,
    );

    await panel.tapOn(groupOf(BoardCommands.zoomIn));
    expect(row(BoardCommands.zoomIn), findsOneWidget);
    expect(row(ItemCommands.create), findsNothing);
  });

  testWidgets(
    "the help menu opens the overview, and Escape leaves its search first",
    (tester) async {
      final panel = await tester.pumpPanel([
        signedIn(ada),
      ], at: PanelLocation.component(const HelpMenu()));
      await panel.tapOn(find.byType(HelpMenu));
      await panel.tapOn(find.text("Keyboard shortcuts"));
      await panel.tapOn(find.byType(TextField));
      await tester.enterText(find.byType(TextField), "undo");
      await panel.settle();

      await panel.press(LogicalKeyboardKey.escape);
      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
      expect(find.text("undo"), findsOneWidget);

      await panel.press(LogicalKeyboardKey.escape);
      expect(find.byType(KeyboardShortcutsDialog), findsNothing);
    },
  );

  testWidgets("the keyboard goes from the search into what it found", (
    tester,
  ) async {
    final panel = await overview(tester);
    await tester.enterText(find.byType(TextField), ItemCommands.create.label);
    await panel.settle();

    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.enter);
    await panel.press(LogicalKeyboardKey.enter);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      focused.findAncestorWidgetOfExactType<CommandRow>()?.command,
      ItemCommands.create,
    );
  });

  testWidgets("standing on a group shows its commands", (tester) async {
    final panel = await overview(tester);
    final second = commandGroups[1].commands.first;
    expect(row(second), findsNothing);

    // Out of the search, over to the groups and into them.
    await panel.press(LogicalKeyboardKey.escape);
    await panel.press(LogicalKeyboardKey.arrowLeft);
    await panel.press(LogicalKeyboardKey.enter);
    await panel.press(LogicalKeyboardKey.arrowDown);
    expect(row(second), findsOneWidget);
  });

  testWidgets("a phone shows all groups below each other", (tester) async {
    await overview(tester, size: const Size(390, 844));
    expect(find.byType(NavigationRow), findsNothing);
    expect(row(commandGroups.first.commands.first), findsOneWidget);
    expect(tester.takeException(), isNull);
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

    await panel.press(LogicalKeyboardKey.escape);
    await pressQuestionMark();
    expect(
      find.byType(KeyboardShortcutsDialog),
      findsNothing,
      reason: "The same key closes it instead of opening a second one",
    );
  });

  testWidgets("a letter a person chose rests while they type", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada, organization: acme)]);
    final change = panel.container
        .read(keyBindingsProvider)
        .change(
          GeneralCommands.showShortcuts,
          const KeyChord(LogicalKeyboardKey.keyJ, shift: true),
        );
    panel.container
        .read(customKeysProvider.notifier)
        .use((change as PossibleKeyChange).bindings);
    await panel.settle();

    Future<void> press() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await panel.settle();
    }

    await panel.enterMode(const InsertMode());
    await press();
    expect(find.byType(KeyboardShortcutsDialog), findsNothing);

    await panel.enterMode(const NormalMode());
    await press();
    expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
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

      await panel.tapOn(find.byTooltip("Replace N"));
      expect(panel.shows("Press your shortcut"), isTrue);
      await panel.press(LogicalKeyboardKey.keyV);

      const v = [KeyChord(LogicalKeyboardKey.keyV)];
      final bindings = panel.container.read(keyBindingsProvider);
      expect(bindings.chordsOf(ItemCommands.create), v);
      expect(
        panel.world.deviceStorage.items[CustomKeys.storageKey],
        jsonEncode({"create": v}),
      );
      expect(find.byTooltip("Replace V"), findsOneWidget);
    });

    testWidgets("a taken key asks before it is taken over", (tester) async {
      final panel = await open(tester, ItemCommands.create);
      KeyBindings bindings() => panel.container.read(keyBindingsProvider);
      const d = KeyChord(LogicalKeyboardKey.keyD);

      await panel.tapOn(find.byTooltip("Add shortcut"));
      await panel.press(LogicalKeyboardKey.keyD);
      expect(
        panel.shows("“${ItemCommands.delete.label}” will still work with"),
        isTrue,
      );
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
      const f = KeyChord(LogicalKeyboardKey.keyF);
      await panel.tapOn(find.byTooltip("Add shortcut"));
      await panel.press(LogicalKeyboardKey.keyD);

      final other = panel.container
          .read(keyBindingsProvider)
          .without(FieldCommands.favoriteColor, f);
      panel.container.read(customKeysProvider.notifier).use(other);
      await panel.settle();
      await panel.press(LogicalKeyboardKey.enter);

      final bindings = panel.container.read(keyBindingsProvider);
      expect(bindings.chordsOf(ItemCommands.create), hasLength(2));
      expect(bindings.chordsOf(FieldCommands.favoriteColor), isEmpty);
    });

    testWidgets("Tab leaves the listener and keeps its new place", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);
      await panel.tapOn(find.byTooltip("Add shortcut"));

      await panel.press(LogicalKeyboardKey.tab);

      expect(panel.shows("Press your shortcut"), isFalse);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot("Add shortcut"),
      );
    });

    testWidgets("a refused key says why and waits for another", (tester) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.byTooltip("Add shortcut"));
      await panel.press(LogicalKeyboardKey.enter);
      expect(
        panel.shows(
          "“${ItemCommands.activate.label}” needs this shortcut. Choose another.",
        ),
        isTrue,
      );

      await panel.press(LogicalKeyboardKey.keyV);
      expect(find.byTooltip("Replace V"), findsOneWidget);
    });

    testWidgets("a command can have no key, and gets its defaults back", (
      tester,
    ) async {
      final panel = await open(tester, ItemCommands.create);

      await panel.tapOn(find.byTooltip("Replace N"));
      await panel.tapOn(find.byTooltip("Remove N from this action"));
      expect(panel.shows("Add shortcut"), isTrue);

      await panel.tapOn(find.byTooltip("Restore default shortcuts"));
      expect(panel.container.read(keyBindingsProvider).custom, isEmpty);
      expect(find.byTooltip("Replace N"), findsOneWidget);
    });

    testWidgets("Delete takes away the key the keyboard is on", (tester) async {
      final panel = await open(tester, ItemCommands.delete);
      final all = panel.container
          .read(keyBindingsProvider)
          .editableChordsOf(ItemCommands.delete);
      expect(all.length, greaterThan(1));

      Focus.of(
        tester.element(
          find.descendant(
            of: find.byTooltip("Replace ${all[1]}"),
            matching: find.byType(ShortcutDisplay),
          ),
        ),
      ).requestFocus();
      await panel.settle();
      await panel.press(LogicalKeyboardKey.delete);

      expect(
        panel.container
            .read(keyBindingsProvider)
            .editableChordsOf(ItemCommands.delete),
        [...all]..removeAt(1),
      );
    });

    testWidgets("pressing somewhere else stops waiting", (tester) async {
      final panel = await open(tester, ItemCommands.create);
      await panel.tapOn(find.byTooltip("Replace N"));

      await tester.tapAt(const Offset(4, 4));
      await panel.settle();

      expect(panel.shows("Press your shortcut"), isFalse);
      expect(find.byTooltip("Replace N"), findsOneWidget);
    });

    testWidgets("a key that always stays the same offers no change", (
      tester,
    ) async {
      await open(tester, ItemCommands.activate);

      expect(find.byTooltip("You can’t change this shortcut."), findsWidgets);
      expect(find.byTooltip("Add shortcut"), findsNothing);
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

      await tester.hold(
        find.text("Restore all defaults"),
        weight: HoldWeight.light,
      );
      await panel.settle();
      expect(panel.container.read(keyBindingsProvider).custom, isEmpty);
    });
  });
}
