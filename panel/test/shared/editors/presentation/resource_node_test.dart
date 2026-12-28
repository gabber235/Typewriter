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
  }) => tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: SizedBox(
            width: 200,
            height: 50,
            child: ResourceNode(
              appearance: skir.ResourceAppearance(
                label: name,
                accent: const Color(0xff607d8b).toSkirColor(),
                icon: skir.Icon.wrapIconify("material-symbols:category"),
              ),
              kind: "Message",
              fact: "Welcome ashore",
              problems: problems,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets("a card says what the entry does under its name", (tester) async {
    final panel = await show(tester, "welcome");
    expect(panel.shows("welcome"), isTrue);
    expect(panel.shows("Welcome ashore"), isTrue);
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
}
