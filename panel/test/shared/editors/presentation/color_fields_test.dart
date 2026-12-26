import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final (:includeAlpha, :showFormatSelector, :name, :title, :draft) in [
    (
      includeAlpha: false,
      showFormatSelector: false,
      name: "Hex",
      title: "Hex",
      draft: "#3498DB",
    ),
    // The selected format already names this field.
    (
      includeAlpha: false,
      showFormatSelector: true,
      name: "Hex",
      title: null,
      draft: "#3498DB",
    ),
    (
      includeAlpha: true,
      showFormatSelector: true,
      name: "ARGB",
      title: "ARGB",
      draft: "#FF3498DB",
    ),
  ]) {
    testWidgets("the $name field ${title == null ? "leaves its title to the "
                  "format selector" : "has a fixed title"} "
        "${showFormatSelector ? "below" : "without"} the selector", (
      tester,
    ) async {
      final colors = <Color>[];
      await tester.showComponent(
        SizedBox(
          width: 400,
          child: ColorFields(
            color: const Color(0xFF7C4DFF),
            format: ColorFieldFormat.hex,
            includeAlpha: includeAlpha,
            enabled: true,
            showFormatSelector: showFormatSelector,
            onFormatChanged: (_) {},
            onChanged: colors.add,
          ),
        ),
      );

      final titles = tester.widgetList<SectionTitle>(find.byType(SectionTitle));
      expect([for (final shown in titles) shown.title], [?title]);
      final field = find.byType(EditableText);
      expect(tester.getSemantics(field).label, name);
      if (title != null) {
        final input = find.byType(EditorTextField);
        expect(
          tester.getRect(input).top -
              tester.getRect(find.byType(SectionTitle)).bottom,
          6,
        );
      }

      await tester.enterText(field, draft);
      await tester.pumpAndSettle();
      expect(colors, [const Color(0xFF3498DB)]);
    });
  }
}
