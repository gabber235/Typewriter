import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final chosen = <String>[];
  setUp(chosen.clear);

  Future<PanelDriver> pumpMenu(
    WidgetTester tester, {
    ButtonHold? hold,
    Command? delete,
    List<Trait> traits = const [],
  }) => tester.pumpPanel(
    traits,
    at: PanelLocation.component(
      ContextMenuRegion(
        items: [
          MenuItem(label: "Open", onPressed: () => chosen.add("Open")),
          const MenuItem(label: "Publish"),
          MenuItem.submenu(
            label: "Move to",
            items: [
              MenuItem(
                label: "Library",
                onPressed: () => chosen.add("Library"),
              ),
              MenuItem(
                label: "Archive",
                onPressed: () => chosen.add("Archive"),
              ),
            ],
          ),
          const MenuItem.divider(),
          MenuItem(
            label: "Delete",
            hold: hold,
            command: delete,
            onPressed: () => chosen.add("Delete"),
          ),
        ],
        child: const Focus(
          autofocus: true,
          child: SizedBox(width: 200, height: 80, child: Text("Book")),
        ),
      ),
    ),
  );

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> openWithPointer(WidgetTester tester) async {
    await tester.tap(find.text("Book"), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
  }

  String? highlighted() => find.semantics
      .byPredicate((_) => true)
      .evaluate()
      .where((node) => node.isFocused && node.spoken.isNotEmpty)
      .lastOrNull
      ?.spoken;

  testWidgets("a menu opened with the keyboard highlights its first entry", (
    tester,
  ) async {
    final panel = await pumpMenu(tester);
    await openWithPointer(tester);
    expect(highlighted(), isNot("Open"));
    await press(tester, LogicalKeyboardKey.escape);
    expect(panel.menu.isOpen, isFalse);

    await press(tester, LogicalKeyboardKey.contextMenu);
    expect(highlighted(), "Open");
  });

  testWidgets("the arrow keys skip disabled entries and wrap around", (
    tester,
  ) async {
    await pumpMenu(tester);
    await press(tester, LogicalKeyboardKey.contextMenu);
    for (final (key, expected) in [
      (LogicalKeyboardKey.arrowDown, "Move to"),
      (LogicalKeyboardKey.arrowDown, "Delete"),
      (LogicalKeyboardKey.arrowDown, "Open"),
      (LogicalKeyboardKey.arrowUp, "Delete"),
      (LogicalKeyboardKey.home, "Open"),
      (LogicalKeyboardKey.end, "Delete"),
    ]) {
      await press(tester, key);
      expect(highlighted(), expected);
    }
  });

  testWidgets("typing jumps to the entry that starts with it", (tester) async {
    await pumpMenu(tester);
    await openWithPointer(tester);
    await press(tester, LogicalKeyboardKey.keyD);
    expect(highlighted(), "Delete");
    await press(tester, LogicalKeyboardKey.enter);
    expect(chosen, ["Delete"]);
  });

  testWidgets("a submenu opens, closes and chooses with the keyboard", (
    tester,
  ) async {
    final panel = await pumpMenu(tester);
    await press(tester, LogicalKeyboardKey.contextMenu);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(highlighted(), "Library");

    for (final back in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.escape,
    ]) {
      await press(tester, back);
      expect(find.text("Library"), findsNothing);
      expect(highlighted(), "Move to");
      await press(tester, LogicalKeyboardKey.enter);
      expect(highlighted(), "Library");
    }

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(chosen, ["Archive"]);
    expect(panel.menu.isOpen, isFalse);
  });

  testWidgets("closing the menu gives focus back to where it was", (
    tester,
  ) async {
    await pumpMenu(tester);
    final before = FocusManager.instance.primaryFocus;
    await press(tester, LogicalKeyboardKey.contextMenu);
    expect(FocusManager.instance.primaryFocus, isNot(before));
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, before);
  });

  testWidgets("the pointer crosses other entries on its way to a submenu", (
    tester,
  ) async {
    await pumpMenu(tester);
    await openWithPointer(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("Move to")));
    await tester.pumpAndSettle();
    final archive = tester.getCenter(find.text("Archive"));

    await mouse.moveBy(const Offset(20, 40));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text("Archive"), findsOneWidget);
    await mouse.moveTo(archive);
    await tester.pumpAndSettle();
    expect(highlighted(), "Archive");

    await mouse.moveTo(tester.getCenter(find.text("Open")));
    await tester.pumpAndSettle();
    expect(find.text("Archive"), findsNothing);
    expect(highlighted(), "Open");
  });

  testWidgets("a submenu without room on its own side opens on the other, and "
      "leaves the entries below in reach", (tester) async {
    await pumpMenu(tester, traits: [window(const Size(390, 700))]);
    await openWithPointer(tester);
    final below = tester.getRect(find.text("Delete"));
    await tester.tap(find.text("Move to"));
    await tester.pumpAndSettle();

    final submenu = tester.getRect(
      find
          .ancestor(
            of: find.text("Archive"),
            matching: find.byType(MenuSurface),
          )
          .first,
    );
    expect(submenu.right, lessThanOrEqualTo(below.left));
    expect(submenu.left, greaterThanOrEqualTo(0));
  });

  testWidgets("an entry that must be held ignores a click and a press", (
    tester,
  ) async {
    const hold = ButtonHold.heavy("The book is gone.");
    final panel = await pumpMenu(tester, hold: hold);
    await openWithPointer(tester);

    await panel.menu.choose("Delete");
    await panel.press(LogicalKeyboardKey.enter);
    expect(chosen, isEmpty);
    expect(panel.menu.isOpen, isTrue);

    await tester.holdAt(panel.menu.rectOf("Delete").center);
    expect(chosen, ["Delete"]);
    expect(panel.menu.isOpen, isFalse);
  });

  testWidgets("letting an entry go early tells to keep holding, and the menu "
      "stays", (tester) async {
    const hold = ButtonHold.heavy("Its pages go too.", about: "HELLO");
    final panel = await pumpMenu(tester, hold: hold);
    await openWithPointer(tester);
    final at = panel.menu.rectOf("Delete").center;

    final finger = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text("Hold to delete HELLO"), findsOneWidget);
    expect(find.text("Its pages go too."), findsOneWidget);
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Keep holding to delete HELLO"), findsOneWidget);
    expect(chosen, isEmpty);
    expect(panel.menu.isOpen, isTrue);
    await tester.pumpAndSettle();
    expect(panel.menu.rectOf("Delete").center, at);
  });

  testWidgets("a screen reader hears what a held entry does and runs it at "
      "once", (tester) async {
    await pumpMenu(tester, hold: const ButtonHold.heavy("The book is gone."));
    await openWithPointer(tester);
    final entry = find.semantics.byLabel("Delete");
    expect(
      entry.evaluate().single.getSemanticsData().hint,
      "Hold to delete. The book is gone.",
    );

    tester.semantics.tap(entry);
    await tester.pumpAndSettle();
    expect(chosen, ["Delete"]);
  });

  testWidgets("what a hold does shows beside the menu, not over it", (
    tester,
  ) async {
    const hold = ButtonHold.heavy("The book is gone.");
    final panel = await pumpMenu(tester, hold: hold);
    await press(tester, LogicalKeyboardKey.contextMenu);
    await press(tester, LogicalKeyboardKey.end);
    await tester.pumpAndSettle(cardAfter);

    expect(
      tester.getRect(find.text("The book is gone.")).left,
      greaterThan(panel.menu.rectOf("Delete").right),
    );
  });

  testWidgets("an entry that must be held can be held with Enter", (
    tester,
  ) async {
    const hold = ButtonHold.heavy("The book is gone.");
    final panel = await pumpMenu(tester, hold: hold);
    await press(tester, LogicalKeyboardKey.contextMenu);
    await press(tester, LogicalKeyboardKey.end);

    await tester.holdKey(LogicalKeyboardKey.enter);

    expect(chosen, ["Delete"]);
    expect(panel.menu.isOpen, isFalse);
  });

  testWidgets("the keys beside an entry work while the menu is open", (
    tester,
  ) async {
    await pumpMenu(tester, delete: ItemCommands.delete);
    await openWithPointer(tester);
    await press(tester, LogicalKeyboardKey.delete);
    expect(chosen, ["Delete"]);
    expect(find.text("Publish"), findsNothing);
  });

  testWidgets("the keys of an entry that must be held hold it", (tester) async {
    await pumpMenu(
      tester,
      hold: const ButtonHold.heavy("The Book is gone for good."),
      delete: ItemCommands.delete,
    );
    await openWithPointer(tester);
    await press(tester, LogicalKeyboardKey.delete);
    expect(chosen, isEmpty);
    await tester.holdKey(LogicalKeyboardKey.delete);
    expect(chosen, ["Delete"]);
  });

  testWidgets("a key that stays down after its hold presses nothing on the "
      "control that has the focus again", (tester) async {
    var presses = 0;
    final trigger = FocusNode();
    addTearDown(trigger.dispose);
    await tester.showComponent(
      ContextMenuRegion(
        items: [
          MenuItem(
            label: "Delete",
            hold: const ButtonHold.heavy("The book is gone."),
            onPressed: () => chosen.add("Delete"),
          ),
        ],
        child: FocusableActionDetector(
          focusNode: trigger,
          autofocus: true,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => presses++,
            ),
          },
          child: const SizedBox(width: 200, height: 80, child: Text("Book")),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.contextMenu);
    await press(tester, LogicalKeyboardKey.end);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    for (var repeat = 0; repeat < 60; repeat++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    }
    expect(chosen, ["Delete"]);
    expect(trigger.hasFocus, isTrue);
    expect(presses, 0);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.enter);
    expect(presses, 1, reason: "a new press works again");
  });
}
