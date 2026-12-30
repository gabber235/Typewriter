import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final source in ['"\u{1F600}', "\u{1F600}"]) {
    testWidgets("a problem at the end of $source keeps its emoji whole", (
      tester,
    ) async {
      final formula = FormulaTextController(text: source)
        ..underline([TextRange.collapsed(source.length)]);
      addTearDown(formula.dispose);
      late TextSpan painted;
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Builder(
            builder: (context) {
              painted = formula.buildTextSpan(
                context: context,
                withComposing: false,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final underlined = painted.children!.cast<TextSpan>().where(
        (it) => it.style?.decoration == TextDecoration.underline,
      );
      expect(underlined.single.text, "\u{1F600}");
    });
  }
}
