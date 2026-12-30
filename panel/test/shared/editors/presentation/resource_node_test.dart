import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<PanelDriver> show(
    WidgetTester tester,
    String name, {
    double text = 1,
    List<String> problems = const [],
    double height = 50,
    double width = 200,
    String? summary = "You carry 25 coins",
    bool named = true,
    String icon = "material-symbols:category",
  }) => tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: SizedBox(
            width: width,
            height: height,
            child: ResourceNode(
              appearance: skir.ResourceAppearance(
                label: name,
                accent: const Color(0xff607d8b).toSkirColor(),
                icon: skir.Icon.wrapIconify(icon),
                kind: "Message",
              ),
              named: named,
              summary: summary,
              problems: [
                for (final problem in problems)
                  PortablePresentationDiagnostic(
                    code: "test",
                    message: problem,
                    severity: skir.DiagnosticSeverity.error,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets("a card says what the entry does under its name", (tester) async {
    final panel = await show(tester, "the_quay");
    expect(panel.shows("The quay"), isTrue);
    expect(panel.shows("You carry 25 coins"), isTrue);
  });

  testWidgets("a card never says one thing twice, and shows its kind softer "
      "while it has no name", (tester) async {
    Color? colorOf(String words) =>
        tester.widget<Text>(find.text(words)).style?.color;
    await show(tester, "message", summary: "Message");
    expect(find.text("Message"), findsOne);

    await show(tester, "Quay", summary: "Message");
    final name = colorOf("Quay");
    await show(tester, "Message", named: false, summary: "Message");

    expect(find.text("Message"), findsOne);
    expect(colorOf("Message"), isNot(name));
  });

  testWidgets("enlarged text never leaves the card", (tester) async {
    await show(tester, "welcome", text: 2);

    final card = tester.getRect(find.byType(ResourceNode));
    for (final words
        in find
            .descendant(
              of: find.byType(ResourceNode),
              matching: find.byType(RichText),
            )
            .evaluate()) {
      final at = tester.getRect(find.byWidget(words.widget));
      expect(card.contains(at.topLeft), isTrue);
      expect(card.contains(at.bottomLeft), isTrue);
    }
  });

  testWidgets("a card tells what is wrong with its entry", (tester) async {
    await show(tester, "welcome", problems: ["The message is empty"]);
    expect(find.byTooltip("The message is empty"), findsOne);
  });

  testWidgets("names that start the same stay apart when they are cut", (
    tester,
  ) async {
    const start = "the_keeper_of_the_old_lighthouse_on_the_rocks_asks_about";
    Future<String> shown(String name) async {
      await show(tester, name);
      return tester.widgetList<Text>(find.byType(Text)).first.data!;
    }

    final morning = await shown("${start}_morning");
    final evening = await shown("${start}_evening");
    expect(morning, allOf(startsWith("The "), endsWith(" morning")));
    expect(evening, endsWith(" evening"));
    expect(
      find.byTooltip("${start}_evening".readable),
      findsOne,
      reason: "pointing at it tells the whole name",
    );
  });

  testWidgets("the first letter of its kind stands in for an icon that cannot "
      "load", (tester) async {
    final panel = await show(tester, "welcome", icon: "missing:icon");
    await tester.pumpAndSettle();
    expect(panel.shows("M"), isTrue);
    expect(find.byIcon(Icons.broken_image), findsNothing);
  });

  testWidgets("an enlarged card uses its room, so nothing has to be told over "
      "it", (tester) async {
    const name = "the_keeper_of_the_old_lighthouse_asks_about_the_storm";
    await show(
      tester,
      name,
      summary: "Nobody has lit that lamp since the storm took the last boat",
      width: 400,
      height: 150,
    );

    final card = tester.getRect(find.byType(ResourceNode));
    final said = tester.getRect(find.textContaining("Nobody has lit"));
    expect(said.width, greaterThan(card.width * 0.7));
    expect(find.text(name.readable), findsOne);
    expect(find.byTooltip(name.readable), findsNothing);
  });

  testWidgets("a sign stands on a card with a problem and on no other", (
    tester,
  ) async {
    await show(tester, "welcome");
    expect(find.byType(ProblemSign), findsNothing);

    await show(tester, "welcome", problems: ["`coins` is unknown"]);
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byType(ResourceNode));
    final sign = tester.getRect(find.byType(ProblemSign));
    expect(sign.overlaps(card), isTrue);
    expect(sign.top, lessThan(card.top), reason: "it breaks the outline");
  });

  testWidgets("a card tells its problems each on a line, with the names as in "
      "a formula", (tester) async {
    await show(
      tester,
      "welcome",
      problems: ["`coins` is unknown", "Expected a value", "Expected a value"],
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(ResourceNode)));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.byType(ProblemLine), findsNWidgets(2));
    expect(find.byTooltip("coins is unknown\nExpected a value"), findsOne);
    final said = tester.widget<RichText>(
      find.byWidgetPredicate(
        (it) => it is RichText && it.text.toPlainText() == "coins is unknown",
      ),
    );
    TextStyle? styleOf(String part) => said.text
        .getSpanForPosition(
          TextPosition(offset: said.text.toPlainText().indexOf(part)),
        )
        ?.style;
    expect(styleOf("coins")?.color, isNotNull);
    expect(styleOf("coins")?.color, isNot(styleOf("is")?.color));
  });

  test("white reads on a card of any color", () {
    for (var hue = 0.0; hue < 360; hue += 15) {
      for (final lightness in [0.2, 0.5, 0.8]) {
        for (final dark in [false, true]) {
          final ground = HSLColor.fromAHSL(
            1,
            hue,
            0.9,
            lightness,
          ).toColor().behindWhite(dark: dark);
          final contrast = 1.05 / (ground.computeLuminance() + 0.05);
          expect(contrast, greaterThan(5.3), reason: "$hue $lightness");
        }
      }
    }
  });
}
