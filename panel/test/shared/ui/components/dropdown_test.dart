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
      "Space and the letters",
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.keyJ,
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
    tester.testTextInput.enterText("17");
    await panel.settle();
    expect(find.text("World 2"), findsNothing);

    await panel.press(LogicalKeyboardKey.enter);

    expect(chosen, ["World 17"]);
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
