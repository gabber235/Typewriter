import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The sidebar with focus inside its navigation, where its resize keys act.
final _sidebar = SizedBox.fromSize(
  size: desktopWindow,
  child: Align(
    alignment: Alignment.centerLeft,
    child: Sidebar(
      child: Focus(
        autofocus: true,
        child: Semantics(
          label: "Navigation",
          container: true,
          child: const SizedBox.expand(),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets("comma shrinks the sidebar and period restores it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(_sidebar),
    );
    final initial = panel.boundsOf("Navigation").width;

    await panel.press(LogicalKeyboardKey.comma);
    expect(panel.boundsOf("Navigation").width, lessThan(initial));

    await panel.press(LogicalKeyboardKey.period);
    expect(panel.boundsOf("Navigation").width, initial);
  });

  testWidgets("slash brings the normal width of the sidebar back", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(_sidebar),
    );
    final initial = panel.boundsOf("Navigation").width;
    await panel.pressShifted(LogicalKeyboardKey.period);
    expect(panel.boundsOf("Navigation").width, greaterThan(initial));

    await panel.press(LogicalKeyboardKey.slash);

    expect(panel.boundsOf("Navigation").width, initial);
  });

  testWidgets("shift resizes the sidebar in larger steps", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(_sidebar),
    );
    final initial = panel.boundsOf("Navigation").width;
    await panel.press(LogicalKeyboardKey.comma);
    final smallStep = initial - panel.boundsOf("Navigation").width;
    await panel.press(LogicalKeyboardKey.period);

    await panel.pressShifted(LogicalKeyboardKey.comma);
    final largeStep = initial - panel.boundsOf("Navigation").width;
    expect(largeStep, greaterThan(smallStep));

    await panel.pressShifted(LogicalKeyboardKey.period);
    expect(panel.boundsOf("Navigation").width, greaterThanOrEqualTo(initial));
  });

  testWidgets("the sidebar fits a window too narrow for its least width", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      window(const Size(390, 844)),
    ], at: PanelLocation.component(_sidebar));

    expect(panel.boundsOf("Navigation").width, lessThan(150));
  });
}
