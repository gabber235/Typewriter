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
}
