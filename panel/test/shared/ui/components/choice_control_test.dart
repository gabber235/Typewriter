import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _letters = ["One", "Two", "Three", "Four"];

List<Choice<String>> _choices(int count) => [
  for (final letter in _letters.take(count))
    Choice(value: letter, label: letter),
];

void main() {
  Future<PanelDriver> show(
    WidgetTester tester, {
    required List<Choice<String>> choices,
    required ValueChanged<String> onSelected,
    String? selected = "One",
    bool enabled = true,
    double width = 360,
  }) => tester.showComponent(
    SizedBox(
      width: width,
      child: ChoiceControl<String>(
        choices: choices,
        selected: selected,
        enabled: enabled,
        onSelected: onSelected,
      ),
    ),
  );

  testWidgets("the piece slides back to the first choice in one go", (
    tester,
  ) async {
    final picked = ValueNotifier("One");
    addTearDown(picked.dispose);
    final panel = await tester.showComponent(
      SizedBox(
        width: 360,
        child: ValueListenableBuilder(
          valueListenable: picked,
          builder: (context, value, _) => ChoiceControl<String>(
            choices: _choices(3),
            selected: value,
            onSelected: (value) => picked.value = value,
          ),
        ),
      ),
      motion: true,
    );

    await panel.tapOn(find.text("Three"));
    await tester.tap(find.text("One"));
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 8));
      expect(tester.takeException(), isNull, reason: "frame $frame");
    }
    expect(picked.value, "One");
  });

  testWidgets("one choice that is picked leaves nothing to show", (
    tester,
  ) async {
    await show(tester, choices: _choices(1), onSelected: (_) {});

    expect(find.text("One"), findsNothing);
  });

  testWidgets("one choice that replaces a missing one still has to be picked", (
    tester,
  ) async {
    final panel = await show(
      tester,
      choices: _choices(1),
      selected: "Removed",
      onSelected: (_) {},
    );

    expect(find.byType(Dropdown<String>), findsOneWidget);
    await panel.tapOn(find.byType(Dropdown<String>));
    expect(find.text("One"), findsOneWidget);
  });

  for (final (count, width, inView) in const [
    (2, 360.0, true),
    (3, 360.0, true),
    (3, 90.0, false),
    (4, 360.0, false),
  ]) {
    testWidgets("$count choices in $width pixels are "
        "${inView ? "all in view" : "in a dropdown"}", (tester) async {
      final chosen = <String>[];
      final panel = await show(
        tester,
        choices: _choices(count),
        width: width,
        onSelected: chosen.add,
      );
      expect(find.text("Two"), inView ? findsOneWidget : findsNothing);

      if (!inView) await panel.tapOn(find.text("One"));
      await panel.tapOn(find.text("Two"));

      expect(chosen, ["Two"]);
    });
  }

  testWidgets(
    "the direction keys choose along the bar and skip what is unavailable",
    (tester) async {
      var selected = "One";
      final panel = await tester.showComponent(
        SizedBox(
          width: 360,
          child: StatefulBuilder(
            builder: (context, setState) => ChoiceBar<String>(
              selected: selected,
              choices: const [
                Choice(value: "One", label: "One"),
                Choice(value: "Two", label: "Two", enabled: false),
                Choice(value: "Three", label: "Three"),
              ],
              onSelected: (value) => setState(() => selected = value),
            ),
          ),
        ),
      );
      await panel.tapOn(find.text("Two"));
      expect(selected, "One");

      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(selected, "Three");
      await panel.press(LogicalKeyboardKey.keyH);
      expect(selected, "One");
    },
  );

  testWidgets("a disabled control ignores clicks", (tester) async {
    final chosen = <String>[];
    await show(
      tester,
      choices: _choices(2),
      enabled: false,
      onSelected: chosen.add,
    );

    await tester.tap(find.text("Two"), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(chosen, isEmpty);
  });
}
