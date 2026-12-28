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
    Map<String, double> exits = const {},
    double height = 50,
    String icon = "material-symbols:category",
  }) => tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: SizedBox(
            width: 200,
            height: height,
            child: ResourceNode(
              appearance: skir.ResourceAppearance(
                label: name,
                accent: const Color(0xff607d8b).toSkirColor(),
                icon: skir.Icon.wrapIconify(icon),
              ),
              kind: "Message",
              fact: "You carry 25 coins",
              problems: problems,
              exits: exits,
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

  testWidgets("the first letter of its kind stands in for an icon that cannot "
      "load", (tester) async {
    final panel = await show(tester, "welcome", icon: "missing:icon");
    await tester.pumpAndSettle();
    expect(panel.shows("M"), isTrue);
    expect(find.byIcon(Icons.broken_image), findsNothing);
  });

  testWidgets("a card with room for them names its exits", (tester) async {
    const exits = {"next": 0.5, "refused": 0.82};
    final low = await show(tester, "welcome", exits: exits);
    expect(low.shows("refused"), isFalse);
  });

  testWidgets("a high card names its exits where their lines leave", (
    tester,
  ) async {
    await show(
      tester,
      "welcome",
      exits: const {"next": 0.5, "refused": 0.82},
      height: 100,
    );
    final card = tester.getRect(find.byType(ResourceNode));
    expect(
      tester.getCenter(find.text("refused")).dy,
      closeTo(card.top + 82, 3),
    );
  });
}
