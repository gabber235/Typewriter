import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  late FocusNode node;
  setUp(() => node = FocusNode());
  tearDown(() => node.dispose());

  InteractionMode mode(PanelDriver panel) =>
      panel.container.read(currentInteractionModeProvider);

  testWidgets("a click opens the list and Escape closes it without choosing", (
    tester,
  ) async {
    final panel = await tester.showComponent(ChoiceDropdown(node));
    await panel.tapOn(find.text("Alpha"));
    expect(panel.shows("Unavailable"), isTrue);

    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.escape);

    expect(panel.shows("Unavailable"), isFalse);
    expect(panel.shows("Alpha"), isTrue);
    expect(node.hasPrimaryFocus, isTrue);
  });

  for (final (name, open, down) in const [
    (
      "Enter and the arrows",
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.arrowDown,
    ),
    (
      "Space and the arrows",
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.arrowDown,
    ),
  ]) {
    testWidgets("$name choose, skipping what is unavailable", (tester) async {
      final panel = await tester.showComponent(ChoiceDropdown(node));
      await panel.press(LogicalKeyboardKey.tab);
      expect(node.hasPrimaryFocus, isTrue);
      expect(panel.shows("Unavailable"), isFalse);

      await panel.press(open);
      expect(panel.shows("Unavailable"), isTrue);
      await panel.press(down);
      await panel.press(open);

      expect(panel.shows("Unavailable"), isFalse);
      expect(panel.shows("Beta"), isTrue);
      expect(node.hasPrimaryFocus, isTrue);
      expect(mode(panel), isA<NormalMode>());
    });
  }

  testWidgets("Tab closes the list and moves on", (tester) async {
    final panel = await tester.showComponent(ChoiceDropdown(node));
    await panel.tapOn(find.text("Alpha"));

    await panel.press(LogicalKeyboardKey.tab);

    expect(panel.shows("Unavailable"), isFalse);
    expect(panel.focused, "Next control");
  });

  testWidgets("the arrows walk over the chosen chips to take one out", (
    tester,
  ) async {
    var chosen = ["Owner", "Admin", "Writer"];
    final panel = await tester.showComponent(
      SizedBox(
        width: 420,
        child: StatefulBuilder(
          builder: (context, setState) => MultiDropdown<String>(
            selected: chosen,
            choices: [
              for (final role in ["Owner", "Admin", "Writer", "Guest"])
                Choice(value: role, label: role),
            ],
            onChanged: (roles) => setState(() => chosen = roles),
          ),
        ),
      ),
    );
    String? aimed() => tester
        .widgetList<PickedChip>(find.byType(PickedChip))
        .where((chip) => chip.aimed)
        .firstOrNull
        ?.label;
    await panel.press(LogicalKeyboardKey.tab);
    await panel.press(LogicalKeyboardKey.enter);

    await panel.press(LogicalKeyboardKey.arrowLeft);
    expect(aimed(), "Writer");
    await panel.press(LogicalKeyboardKey.arrowLeft);
    expect(aimed(), "Admin");
    await panel.press(LogicalKeyboardKey.backspace);
    expect(chosen, ["Owner", "Writer"]);
    expect(aimed(), "Owner");
    await panel.press(LogicalKeyboardKey.arrowRight);
    await panel.press(LogicalKeyboardKey.arrowRight);
    expect(aimed(), isNull, reason: "back in the search");

    await panel.press(LogicalKeyboardKey.arrowLeft);
    await tester.enterText(find.byType(EditableText), "g");
    await tester.pump();
    expect(aimed(), isNull, reason: "typing goes on in the search");
    expect(chosen, ["Owner", "Writer"]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("a long list is searched by typing", (tester) async {
    final chosen = <String>[];
    final panel = await tester.showComponent(
      SizedBox(
        width: 300,
        child: Dropdown<String>(
          selected: "World 1",
          choices: [
            for (var index = 1; index <= 20; index++)
              Choice(value: "World $index", label: "World $index"),
          ],
          onSelected: chosen.add,
        ),
      ),
    );
    await panel.tapOn(find.text("World 1"));
    expect(find.byType(TextField), findsOneWidget);
    tester.testTextInput.enterText("17");
    await panel.settle();
    expect(find.text("World 2"), findsNothing);

    await panel.press(LogicalKeyboardKey.enter);

    expect(chosen, ["World 17"]);
  });

  testWidgets("a list without a search is walked with the letters", (
    tester,
  ) async {
    final chosen = <String>[];
    final panel = await tester.showComponent(
      SizedBox(
        width: 300,
        child: Dropdown<String>(
          selected: "Alpha",
          searchable: false,
          choices: const [
            Choice(value: "Alpha", label: "Alpha"),
            Choice(value: "Beta", label: "Beta"),
          ],
          onSelected: chosen.add,
        ),
      ),
    );
    await panel.tapOn(find.text("Alpha"));
    expect(find.byType(TextField), findsNothing);

    await panel.press(LogicalKeyboardKey.keyJ);
    await panel.press(LogicalKeyboardKey.enter);

    expect(chosen, ["Beta"]);
  });

  testWidgets("a far choice is in view when its list opens", (tester) async {
    final panel = await tester.showComponent(
      SizedBox(
        width: 300,
        child: Dropdown<String>(
          selected: "World 90",
          choices: [
            for (var index = 1; index <= 100; index++)
              Choice(value: "World $index", label: "World $index"),
          ],
          onSelected: (_) {},
        ),
      ),
    );
    await panel.tapOn(find.text("World 90"));

    expect(find.text("World 91"), findsOneWidget);
    expect(find.text("World 1"), findsNothing);
  });

  testWidgets("clicking elsewhere closes the list and reaches what was "
      "clicked", (tester) async {
    final panel = await tester.showComponent(ChoiceDropdown(node));
    await panel.tapOn(find.text("Alpha"));
    expect(panel.shows("Unavailable"), isTrue);

    await tester.tapAt(const Offset(4, 4));
    await panel.settle();

    expect(panel.shows("Unavailable"), isFalse);
    expect(node.hasPrimaryFocus, isTrue);
  });

  group("several choices", () {
    Future<PanelDriver> show(
      WidgetTester tester, {
      List<String> picked = const [],
      bool enabled = true,
    }) {
      return tester.showComponent(
        SizedBox(
          width: 400,
          child: HookBuilder(
            builder: (context) {
              final selected = useState(picked);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MultiDropdown<String>(
                    focusNode: node,
                    enabled: enabled,
                    look: const FieldLook(hint: "Choose letters"),
                    selected: selected.value,
                    choices: const [
                      Choice(value: "alpha", label: "Alpha"),
                      Choice(
                        value: "blocked",
                        label: "Blocked",
                        enabled: false,
                      ),
                      Choice(value: "beta", label: "Beta"),
                    ],
                    onChanged: (letters) => selected.value = letters,
                  ),
                  Text("Picked ${selected.value.join(", ")}"),
                ],
              );
            },
          ),
        ),
      );
    }

    testWidgets("the list stays open until Escape", (tester) async {
      final panel = await show(tester);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.enter);

      await panel.press(LogicalKeyboardKey.enter);
      await panel.press(LogicalKeyboardKey.arrowDown);
      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.shows("Picked alpha, beta"), isTrue);
      expect(panel.shows("Blocked"), isTrue);

      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.shows("Picked alpha"), isTrue);

      await panel.press(LogicalKeyboardKey.escape);
      expect(panel.shows("Blocked"), isFalse);
      expect(node.hasPrimaryFocus, isTrue);
    });

    testWidgets("a picked choice is taken away in the field", (tester) async {
      final panel = await show(tester, picked: ["alpha", "beta"]);

      await panel.tapOn(find.bySemanticsLabel("Remove Alpha"));

      expect(panel.shows("Picked beta"), isTrue);
      expect(panel.shows("Blocked"), isFalse);
    });

    testWidgets("typing finds a choice, and Backspace takes out the last one", (
      tester,
    ) async {
      final panel = await show(tester, picked: ["alpha"]);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.enter);

      tester.testTextInput.enterText("be");
      await panel.settle();
      expect(panel.shows("Blocked"), isFalse);
      await panel.press(LogicalKeyboardKey.enter);
      expect(panel.shows("Picked alpha, beta"), isTrue);

      tester.testTextInput.enterText("");
      await panel.settle();
      await panel.press(LogicalKeyboardKey.backspace);
      expect(panel.shows("Picked alpha"), isTrue);

      await panel.press(LogicalKeyboardKey.backspace);
      expect(panel.shows("Picked "), isTrue);
      tester.testTextInput.enterText("be");
      await panel.settle();
      await panel.press(LogicalKeyboardKey.enter);
      expect(
        panel.shows("Picked beta"),
        isTrue,
        reason: "typing goes on without the last chip",
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets("moving through the list leaves every tick as it is", (
      tester,
    ) async {
      final panel = await show(tester, picked: ["alpha"]);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.enter);
      Element tick(String label) => tester.element(
        find.descendant(
          of: find.widgetWithText(MenuRow, label),
          matching: find.byType(CheckMark),
        ),
      );
      final alpha = tick("Alpha");
      final beta = tick("Beta");

      await panel.press(LogicalKeyboardKey.arrowDown);

      // A tick that moved to another row would be drawn as if it changed.
      expect(tick("Alpha"), same(alpha));
      expect(tick("Beta"), same(beta));
    });

    testWidgets("a disabled one neither opens nor loses a choice", (
      tester,
    ) async {
      final panel = await show(tester, picked: ["alpha"], enabled: false);

      expect(find.bySemanticsLabel("Remove Alpha"), findsNothing);
      await tester.tap(find.text("Alpha"), warnIfMissed: false);
      await panel.settle();

      expect(panel.shows("Blocked"), isFalse);
      expect(panel.shows("Picked alpha"), isTrue);
    });
  });
}
