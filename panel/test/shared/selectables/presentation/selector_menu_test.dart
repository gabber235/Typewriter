import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final chosen = <String>[];
  setUp(chosen.clear);

  Future<PanelDriver> openMenu(WidgetTester tester) async {
    ChoiceMenuEntry entry(String label, {bool checked = false}) =>
        ChoiceMenuEntry(
          label: label,
          checked: checked,
          onSelected: () => chosen.add(label),
        );
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SelectorPopup<String>(
          choices: const AsyncData([]),
          face: (_) =>
              const SelectorFace(label: "Choose book", icon: Icon(Icons.book)),
          contentBuilder: (_, _, _) => ChoiceMenu(
            searchable: true,
            searchHint: "Search books",
            sections: [
              ChoiceMenuSection(
                entries: [
                  entry("Atlas"),
                  entry("Dawn", checked: true),
                  entry("Zebra"),
                ],
              ),
              ChoiceMenuSection(entries: [entry("Manage books")]),
            ],
          ),
        ),
      ),
    );
    await panel.tapOn(find.text("Choose book"));
    return panel;
  }

  String highlighted(WidgetTester tester) => tester
      .widgetList<MenuRow>(find.byType(MenuRow))
      .singleWhere((row) => row.highlighted)
      .label;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  testWidgets("a selector opens on the current choice", (tester) async {
    await openMenu(tester);
    expect(highlighted(tester), "Dawn");
  });

  testWidgets("the arrow keys walk through every section and wrap", (
    tester,
  ) async {
    await openMenu(tester);
    for (final (key, expected) in [
      (LogicalKeyboardKey.arrowDown, "Zebra"),
      (LogicalKeyboardKey.arrowDown, "Manage books"),
      (LogicalKeyboardKey.arrowDown, "Atlas"),
      (LogicalKeyboardKey.arrowUp, "Manage books"),
    ]) {
      await press(tester, key);
      expect(highlighted(tester), expected);
    }
    await press(tester, LogicalKeyboardKey.enter);
    expect(chosen, ["Manage books"]);
  });

  testWidgets("typing right after opening filters, and Enter takes the first", (
    tester,
  ) async {
    final panel = await openMenu(tester);
    tester.testTextInput.enterText("a");
    await tester.pumpAndSettle();
    tester.testTextInput.enterText("ze");
    await tester.pumpAndSettle();

    expect(panel.shows("Atlas"), isFalse);
    expect(highlighted(tester), "Zebra");
    await press(tester, LogicalKeyboardKey.enter);
    expect(chosen, ["Zebra"]);
  });

  testWidgets("a search without a match says so", (tester) async {
    final panel = await openMenu(tester);
    tester.testTextInput.enterText("quill");
    await tester.pumpAndSettle();
    expect(panel.shows("Nothing matches “quill”"), isTrue);
  });

  testWidgets("Escape closes the selector", (tester) async {
    await openMenu(tester);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(ChoiceMenu), findsNothing);
    expect(chosen, isEmpty);
  });
}
