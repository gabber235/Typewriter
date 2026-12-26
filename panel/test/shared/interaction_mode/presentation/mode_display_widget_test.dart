import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a mode without a display shows no indicator", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(ModeDisplayWidget()),
    );

    await panel.enterMode(PlainTestMode());

    expect(panel.shows("Test Display"), isFalse);
  });

  testWidgets("entering a mode with a display shows its indicator", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(ModeDisplayWidget()),
    );
    await panel.enterMode(PlainTestMode());

    await panel.enterMode(DisplayTestMode());

    expect(panel.shows("Test Display"), isTrue);
  });

  testWidgets("leaving a mode with a display removes its indicator", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(ModeDisplayWidget()),
    );
    await panel.enterMode(DisplayTestMode());
    expect(panel.shows("Test Display"), isTrue);

    await panel.enterMode(PlainTestMode());

    expect(panel.shows("Test Display"), isFalse);
  });

  const moveColors = (
    seed: Color(0xFF00B8A0),
    light: Color(0xFF006956),
    dark: Color(0xFF66E0C9),
  );
  const resizeColors = (
    seed: Color(0xFF009FFF),
    light: Color(0xFF005C99),
    dark: Color(0xFF70C6FF),
  );
  for (final (name, mode, label, colors) in [
    ("graph move", const GraphMoveMode(), "MOVE", moveColors),
    ("timeline move", const TimelineMoveMode(), "MOVE", moveColors),
    (
      "insert",
      const InsertMode(),
      "INSERT",
      (
        seed: const Color(0xFF9166EC),
        light: const Color(0xFF6334AC),
        dark: const Color(0xFFC3A6FF),
      ),
    ),
    ("graph resize", GraphResizeMode(), "RESIZE", resizeColors),
    for (final edge in [
      TimelineInteractionMode.resizeStart,
      TimelineInteractionMode.resizeEnd,
    ])
      (
        "timeline ${edge.name}",
        TimelineResizeMode(mode: edge),
        "RESIZE",
        resizeColors,
      ),
  ]) {
    for (final (brightness, textColor) in [
      (Brightness.light, colors.light),
      (Brightness.dark, colors.dark),
    ]) {
      testWidgets(
        "the $name indicator has its readable color in ${brightness.name}",
        (tester) => _expectIndicator(
          tester,
          mode: mode,
          label: label,
          brightness: brightness,
          seed: colors.seed,
          textColor: textColor,
        ),
      );
    }
  }

  for (final (brightness, neutral) in [
    (Brightness.light, const Color(0xFF43474E)),
    (Brightness.dark, const Color(0xFFC4C6CF)),
  ]) {
    testWidgets(
      "the normal indicator is readable neutral in ${brightness.name}",
      (tester) => _expectIndicator(
        tester,
        mode: const NormalMode(),
        label: "NORMAL",
        brightness: brightness,
        seed: neutral,
        textColor: neutral,
      ),
    );
  }
}

Future<void> _expectIndicator(
  WidgetTester tester, {
  required InteractionMode mode,
  required String label,
  required Brightness brightness,
  required Color seed,
  required Color textColor,
}) async {
  final theme = buildTheme(brightness);
  final panel = await tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      Theme(data: theme, child: const ModeDisplayWidget()),
    ),
  );

  await panel.enterMode(mode);

  final paragraph = tester.paragraphOf(label);
  final background = paintedBackgroundBehind(paragraph);
  expect(paragraph.text.style!.color, isSameColorAs(textColor));
  expect(
    background,
    isSameColorAs(
      Color.alphaBlend(
        seed.withValues(alpha: brightness == Brightness.dark ? 0.16 : 0.12),
        theme.colors.canvas,
      ),
    ),
  );
  expect(wcagContrast(background, textColor), greaterThanOrEqualTo(4.5));
}
