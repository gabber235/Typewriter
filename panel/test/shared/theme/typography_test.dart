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

  // Loaded before any test, since a font arriving during one schedules a frame.
  setUpAll(() async {
    for (final (style, file) in [
      (
        text.labelLarge!,
        "IBM_Plex_Sans/IBMPlexSans-VariableFont_wdth,wght.ttf",
      ),
      (text.labelLarge!.technical, "Lilex/Lilex-VariableFont_wght.ttf"),
    ]) {
      final font = FontLoader(style.fontFamily!)
        ..addFont(rootBundle.load("assets/fonts/$file"));
      await font.load();
    }
  });

  test("headings and titles use Lilex, prose and labels IBM Plex Sans", () {
    expect(
      {
        for (final style in [...majorHeadings, ...titles]) style.fontFamily,
      },
      {"Lilex"},
    );
    expect(
      {
        for (final style in [...prose, ...labels]) style.fontFamily,
      },
      {"IBMPlexSans"},
    );
  });

  test("only major headings are bold and labels stay quieter than titles", () {
    expect(majorHeadings.map(_weightOf), everyElement(700));
    expect(titles.map(_weightOf), everyElement(600));
    expect(labels.map(_weightOf), everyElement(500));
    expect(prose.map(_weightOf), everyElement(400));
  });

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

  testWidgets("compact components keep their text at 12 or larger", (
    tester,
  ) async {
    await tester.pumpPanel(
      [window(const Size(360, 720))],
      at: PanelLocation.component(
        const Column(
          children: [
            PageHeading(title: "Members", subtext: "People in this realm"),
            ConnectionIndicator(isOnline: true),
            TypeBadge(
              icon: Icons.link,
              label: "Single use",
              color: Colors.black,
              backgroundColor: Colors.white,
            ),
            SearchResultTypeLabel(label: "Quest"),
            SmallErrorScreen(title: "Failed", message: "No connection"),
          ],
        ),
      ),
    );

    for (final label in [
      "People in this realm",
      "Online",
      "Single use",
      "Quest",
      "No connection",
    ]) {
      expect(
        tester.paragraphOf(label).text.style!.fontSize,
        greaterThanOrEqualTo(12),
        reason: label,
      );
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

  testWidgets("capitals sit in the middle of every button", (tester) async {
    final label = text.labelLarge!.technical;
    void press() {}
    const icon = Icon(Icons.add);
    const labels = ["Soft", "Solid", "Plain", "Disabled", "With icon"];
    for (final scale in [1.0, 2.0]) {
      await tester.showComponent(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Column(
            children: [
              Button(
                label: "Solid",
                strength: ButtonStrength.solid,
                onPressed: press,
              ),
              Button(label: "Soft", onPressed: press),
              Button(
                label: "Plain",
                strength: ButtonStrength.plain,
                onPressed: press,
              ),
              const Button(
                label: "Disabled",
                strength: ButtonStrength.solid,
                onPressed: null,
              ),
              Button(
                label: "With icon",
                strength: ButtonStrength.solid,
                onPressed: press,
                icon: icon,
              ),
            ],
          ),
        ),
      );

      for (final name in labels) {
        final paragraph = tester.paragraphOf(name);
        final style = paragraph.text.style!;
        expect(style.fontFamily, label.fontFamily, reason: name);
        expect(style.fontSize, label.fontSize, reason: name);
        expect(_weightOf(style), 600, reason: name);

        // The capital H of Lilex is 698 of 1000 units tall.
        final capitalHeight = 0.698 * paragraph.scaledFontSize;
        final baseline = paragraph.getDryBaseline(
          paragraph.constraints,
          TextBaseline.alphabetic,
        )!;
        final surface = tester.getRect(
          find
              .ancestor(of: find.text(name), matching: find.byType(Button))
              .first,
        );
        expect(
          tester.getRect(find.text(name)).top + baseline - capitalHeight / 2,
          moreOrLessEquals(surface.center.dy, epsilon: 0.25),
          reason: "$name at $scale",
        );
      }
    }
  });

  test("menus and tabs keep the leading of their label role", () {
    expect(
      theme.menuButtonTheme.style!.textStyle!.resolve({}),
      text.labelMedium,
    );
    expect(theme.tabBarTheme.labelStyle, text.labelLarge);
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
