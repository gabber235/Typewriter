import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  // Loaded before any test, since a font arriving during one schedules a frame.
  setUpAll(
    () =>
        (FontLoader("IBMPlexSans")..addFont(
              rootBundle.load(
                "assets/fonts/IBM_Plex_Sans/"
                "IBMPlexSans-VariableFont_wdth,wght.ttf",
              ),
            ))
            .load(),
  );

  final backgrounds = <String, Color?>{
    "the theme's key color": null,
    "black": Colors.black,
    "white": Colors.white,
    "a saturated blue": const Color(0xFF1565C0),
    "a light yellow": const Color(0xFFFFF59D),
  };

  for (final theme in [null, dark]) {
    for (final MapEntry(key: name, value: background) in backgrounds.entries) {
      testWidgets("a solid key on $name stays readable"
          "${theme == null ? "" : " in the dark theme"}", (tester) async {
        await tester.pumpPanel(
          [?theme],
          at: PanelLocation.component(
            ShortcutDisplay(
              shortcut: const SingleActivator(LogicalKeyboardKey.keyA),
              style: KeyStyle.solid(backgroundColor: background),
            ),
          ),
        );

        final label = tester.renderObject<RenderParagraph>(find.text("A"));
        final key = paintedBackgroundBehind(label);

        expect(
          wcagContrast(label.text.style!.color!, key),
          greaterThanOrEqualTo(4.5),
        );
      });
    }
  }

  for (final MapEntry(key: name, value: style) in const {
    "a solid": KeyStyle.solid(),
    "an outlined": KeyStyle.outline(),
  }.entries) {
    testWidgets("$name key grows with its label at larger text", (
      tester,
    ) async {
      for (final (scaler, size) in const [
        (TextScaler.noScaling, 20.0),
        (NonlinearTextScaler(), 24.8),
        (TextScaler.linear(2), 32.0),
      ]) {
        await tester._showKey(LogicalKeyboardKey.digit8, style, scaler);
        final label = tester.paragraphOf("8");
        final key = tester.getSize(find.byType(LogicalKeyBoardDisplay));

        expect(key.width, closeTo(size, 0.01), reason: "$scaler");
        expect(key.height, closeTo(size, 0.01), reason: "$scaler");
        expect(label.size, label.textSize, reason: "$scaler");

        // A key that shows a symbol stays as tall as the letters beside it.
        await tester._showKey(LogicalKeyboardKey.enter, style, scaler);
        expect(
          tester.getSize(find.byType(LogicalKeyBoardDisplay)).height,
          closeTo(size, 0.01),
          reason: "$scaler",
        );
        expect(
          tester.getSize(find.byType(Icon)).height,
          closeTo(scaler.scale(12), 0.01),
          reason: "$scaler",
        );
      }
    });
  }
}

extension on WidgetTester {
  Future<void> _showKey(
    LogicalKeyboardKey key,
    KeyStyle style,
    TextScaler scaler,
  ) async {
    await pumpWidget(const SizedBox.shrink());
    await showComponent(
      MediaQuery(
        data: MediaQueryData(textScaler: scaler),
        child: Center(
          child: ShortcutDisplay(shortcut: SingleActivator(key), style: style),
        ),
      ),
    );
  }
}
