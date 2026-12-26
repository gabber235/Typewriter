import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final isDark in [false, true]) {
    final theme = isDark ? "dark" : "light";
    final colors = buildTypewriterColors(
      isDark ? Brightness.dark : Brightness.light,
    );

    Future<void> show(WidgetTester tester, Color fill, {bool enabled = true}) =>
        tester.pumpPanel(
          [if (isDark) dark],
          at: PanelLocation.component(
            ColoredBox(
              color: fill,
              child: Surface(
                color: fill,
                child: SizedBox(
                  width: 400,
                  child: EditorTextField(
                    enabled: enabled,
                    semanticLabel: "Name",
                    decoration: const InputDecoration(
                      helperText: "Only members can see the name",
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    Color painted(WidgetTester tester) =>
        tester.paragraphOf("Only members can see the name").text.style!.color!;

    for (final (name, fill) in [
      ("canvas", colors.canvas),
      ("surface", colors.surface),
      ("container", colors.surfaceContainer),
      ("raised surface", colors.surfaceRaised),
      ("emphasized surface", colors.surfaceEmphasized),
    ]) {
      testWidgets("$theme helper text is readable on the $name", (
        tester,
      ) async {
        await show(tester, fill);

        final contrast = wcagContrast(painted(tester), fill);
        expect(contrast, greaterThanOrEqualTo(4.5));
        expect(contrast, lessThan(wcagContrast(colors.contentSecondary, fill)));
      });
    }

    testWidgets("$theme helper text dims with its disabled field", (
      tester,
    ) async {
      await show(tester, colors.surfaceRaised, enabled: false);

      expect(painted(tester), isSameColorAs(colors.contentDisabled));
    });
  }
}
