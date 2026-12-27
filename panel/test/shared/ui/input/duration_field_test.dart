import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  late PanelDriver panel;
  late List<Duration> chosen;

  Future<void> show(
    WidgetTester tester, {
    Duration value = const Duration(days: 7),
    double width = 600,
  }) async {
    chosen = [];
    panel = await tester.showComponent(
      SizedBox(
        width: width,
        child: HookBuilder(
          builder: (context) {
            final current = useState(value);
            return DurationField(
              semanticLabel: "Expires after",
              value: current.value,
              format: const DurationFormat(minimum: Duration(hours: 1)),
              suggestions: const [Duration(hours: 1), Duration(days: 30)],
              onChanged: (next) {
                chosen.add(next);
                current.value = next;
              },
            );
          },
        ),
      ),
    );
  }

  testWidgets("a duration under the minimum is refused and not used", (
    tester,
  ) async {
    await show(tester);
    final field = panel.field("Expires after");

    await field.typeAndRest("30m");
    expect(panel.shows("Use at least 1 hour"), isTrue);
    expect(chosen, isEmpty);

    await field.type("2h");
    expect(panel.shows("Use at least 1 hour"), isFalse);
    expect(chosen.last, const Duration(hours: 2));
  });

  testWidgets("typing says in full what it means", (tester) async {
    await show(tester);
    await panel.field("Expires after").type("1.5 days");
    await panel.settle();
    expect(panel.shows("1 day and 12 hours"), isTrue);
  });

  testWidgets("the arrows change the part at the cursor", (tester) async {
    await show(tester);
    final field = panel.field("Expires after");
    await field.type("2d 5h 10m");
    final text = tester.widget<EditableText>(find.byType(EditableText));
    text.controller.selection = const TextSelection.collapsed(offset: 4);

    await panel.press(LogicalKeyboardKey.arrowUp);
    expect(field.value, "2d 6h 10m");
    expect(chosen.last, const Duration(days: 2, hours: 6, minutes: 10));

    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.arrowDown);
    expect(field.value, "2d 4h 10m");
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final (room, width) in [("beside", 600.0), ("below", 300.0)]) {
    testWidgets("a suggestion $room the text is one click or key away", (
      tester,
    ) async {
      await show(tester, width: width);
      await panel.tapOn(find.text("30d"));
      expect(chosen, [const Duration(days: 30)]);

      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.digit1);
      expect(chosen.last, const Duration(hours: 1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }
}
