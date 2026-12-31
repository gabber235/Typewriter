import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the normal mode says nothing", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(ModeDisplayWidget()),
    );

    await panel.enterMode(const NormalMode());

    expect(find.byType(Text), findsNothing);
  });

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

  testWidgets("insert, move and resize chips stay readable in both themes", (
    tester,
  ) async {
    final brightness = ValueNotifier(Brightness.light);
    addTearDown(brightness.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ValueListenableBuilder(
          valueListenable: brightness,
          builder: (_, value, _) =>
              Theme(data: buildTheme(value), child: const ModeDisplayWidget()),
        ),
      ),
    );

    for (final value in Brightness.values) {
      brightness.value = value;
      await tester.pump();
      for (final (mode, label) in [
        (const InsertMode(), "INSERT"),
        (const GraphMoveMode(), "MOVE"),
        (GraphResizeMode(), "RESIZE"),
      ]) {
        await panel.enterMode(mode);
        final paragraph = tester.paragraphOf(label);
        final ink = paragraph.text.style!.color!;
        final background = paintedBackgroundBehind(paragraph);
        expect(
          wcagContrast(background, ink),
          greaterThanOrEqualTo(4.5),
          reason: "$label in ${value.name}",
        );
      }
    }
  });
}
