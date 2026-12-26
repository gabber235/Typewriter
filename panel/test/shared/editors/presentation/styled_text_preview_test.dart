import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final theme in [null, dark]) {
    testWidgets("text without a color is readable"
        "${theme == null ? "" : " in the dark theme"}", (tester) async {
      await tester.pumpPanel(
        [?theme],
        at: PanelLocation.component(
          const StyledTextPreview(
            runs: [
              StyledTextRun("Press "),
              StyledTextRun("key.jump", placeholder: true),
            ],
          ),
        ),
      );

      final preview = find.byType(StyledTextPreview);
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: preview, matching: find.byType(DecoratedBox)),
      );
      final ground = (box.decoration as BoxDecoration).color!;
      final text = tester.widget<RichText>(
        find.descendant(of: preview, matching: find.byType(RichText)),
      );
      final shown = <String>[];
      text.text.visitChildren((span) {
        if (span case TextSpan(text: final words?, :final style?)) {
          shown.add(words);
          final behind = Color.alphaBlend(
            style.backgroundColor ?? ground,
            ground,
          );
          expect(
            wcagContrast(style.color!, behind),
            greaterThanOrEqualTo(4.5),
            reason: words,
          );
        }
        return true;
      });
      expect(shown, ["Press ", "key.jump"]);
    });
  }
}
