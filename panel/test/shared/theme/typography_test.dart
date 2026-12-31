import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

double _weightOf(TextStyle style) =>
    style.fontVariations!.singleWhere((axis) => axis.axis == "wght").value;

void main() {
  final theme = buildTheme(Brightness.light);
  final text = theme.textTheme;
  final majorHeadings = [
    text.displayLarge!,
    text.displayMedium!,
    text.displaySmall!,
    text.headlineLarge!,
    text.headlineMedium!,
  ];
  final titles = [
    text.headlineSmall!,
    text.titleLarge!,
    text.titleMedium!,
    text.titleSmall!,
  ];
  final prose = [text.bodyLarge!, text.bodyMedium!, text.bodySmall!];
  final labels = [text.labelLarge!, text.labelMedium!, text.labelSmall!];

  test("no role is smaller than 12 and menu commands are at least 13", () {
    for (final style in [...majorHeadings, ...titles, ...prose, ...labels]) {
      expect(style.fontSize, greaterThanOrEqualTo(12));
    }
    final command = theme.menuButtonTheme.style!.textStyle!.resolve({})!;
    expect(command.fontSize, greaterThanOrEqualTo(13));
  });

  testWidgets("every theme font is bundled upright and italic", (tester) async {
    final manifest = jsonDecode(
      await rootBundle.loadString("FontManifest.json"),
    ) as List<Object?>;
    final styles = {
      for (final family in manifest.cast<Map<String, Object?>>())
        family["family"]: {
          for (final font in (family["fonts"]! as List<Object?>).cast<Map>())
            font["style"] ?? "normal",
        },
    };
    for (final style in [...majorHeadings, ...titles, ...prose, ...labels]) {
      expect(styles[style.fontFamily], {"normal", "italic"});
    }
  });

  testWidgets("action row commands read at 13 and their keys at 12", (
    tester,
  ) async {
    await tester.showComponent(
      ActionSet(
        shortcuts: [
          ActionShortcut(
            command: ItemCommands.delete,
            label: "Remove",
            priority: 0,
            onInvoke: (_) {},
          ),
        ],
        child: const ActionRow(),
      ),
    );

    double sizeOf(String label) =>
        tester.paragraphOf(label).text.style!.fontSize!;
    expect(sizeOf("Remove"), greaterThanOrEqualTo(13));
    expect(sizeOf("Del"), greaterThanOrEqualTo(12));
  });

  testWidgets("a hex color is edited as technical text", (tester) async {
    await tester.showComponent(
      ColorFields(
        color: Colors.red,
        format: ColorFieldFormat.hex,
        includeAlpha: false,
        enabled: true,
        onFormatChanged: (_) {},
        onChanged: (_) {},
      ),
    );

    final style = tester.widget<EditableText>(find.byType(EditableText)).style;
    expect(style.fontFamily, "Lilex");
    expect(_weightOf(style), inInclusiveRange(400, 500));
  });
}
