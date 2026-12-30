import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

Finder _on(String card, String words) => find.descendant(
  of: find.ancestor(
    of: find.text(card),
    matching: find.byType(ResourceCardFrame),
  ),
  matching: find.text(words),
);

/// Cards whose pieces come from types of an extension the panel knows nothing
/// about.
void main() {
  final document = ExampleRealm.conformance.content.document;
  final page = ExampleRealm.conformance.content.named
      .firstWhere((it) => it.$1.endsWith(": Everything the extension adds"))
      .$2;

  Future<PanelDriver> openPage(WidgetTester tester) async {
    final panel = await tester.pumpPanel(
      [
        signedIn(ada, organization: acme),
        exampleRealm(definitions: ExampleRealm.conformance),
      ],
      at: PanelLocation.route(
        const RealmRouteTree().surface(
          AuthoringScope(
            organizationId: acme.organizationId,
            realmId: skir.recordId("realm_instance:main"),
          ),
          document.open(page),
        ),
      ),
    );
    await panel.eventually(() => find.byType(Graph).evaluate().isNotEmpty);
    return panel;
  }

  ResourceCardFrame cardOf(WidgetTester tester, String name) =>
      tester.widget<ResourceCardFrame>(
        find.ancestor(
          of: find.text(name),
          matching: find.byType(ResourceCardFrame),
        ),
      );

  /// Whether the outline of the card has a hole where a ticket has one.
  bool isTicket(ResourceCardFrame card) {
    final path = card.outline.getOuterPath(const Rect.fromLTWH(0, 0, 200, 50));
    return !path.contains(const Offset(50, 3)) &&
        !path.contains(const Offset(50, 47)) &&
        path.contains(const Offset(100, 3));
  }

  testWidgets("a card takes the pieces its type says nothing about from the "
      "types above it", (tester) async {
    final panel = await openPage(tester);

    for (final shop in ["Fruit of the season", "Bread at the quay"]) {
      expect(isTicket(cardOf(tester, shop)), isTrue, reason: shop);
      expect(_on(shop, "Open"), findsOne, reason: shop);
    }
    // It only says what is on the sign, with a value it tells about itself.
    expect(isTicket(cardOf(tester, "Fish of the day")), isTrue);
    expect(_on("Fish of the day", "2 days"), findsOne);
    expect(isTicket(cardOf(tester, "To the lighthouse")), isFalse);
    expect(find.textContaining("Part "), findsNothing);
    expect(panel.shows("Bread at the quay"), isTrue);
  });

  testWidgets("a card shows the summary its type tells, the kind when none "
      "does, and nothing when it has none", (tester) async {
    await openPage(tester);

    expect(_on("Bread at the quay", "4 coins"), findsOne);
    expect(_on("To the lighthouse", "Shows the way"), findsOne);
    expect(_on("Fish of the day", "Fish Stall"), findsOne);
    expect(_on("Fruit of the season", "Market Stall"), findsNothing);
  });

  testWidgets("a card a type puts together itself fills its place, with its "
      "words in the middle", (tester) async {
    await openPage(tester);
    Rect frame(String name) => tester.getRect(
      find.ancestor(
        of: find.text(name),
        matching: find.byType(ResourceCardFrame),
      ),
    );

    final sign = frame("To the lighthouse");
    expect(sign.size, frame("Bread at the quay").size);
    final words = tester
        .getRect(find.text("To the lighthouse"))
        .expandToInclude(
          tester.getRect(_on("To the lighthouse", "Shows the way")),
        );
    expect(words.center.dy, closeTo(sign.center.dy, 1.5));
  });

  testWidgets("a card with large words leaves out a summary that has no room, "
      "and keeps its name in the middle", (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openPage(tester);

    final card = tester.getRect(
      find.ancestor(
        of: find.text("Bread at the quay"),
        matching: find.byType(ResourceCardFrame),
      ),
    );
    final name = tester.getRect(find.text("Bread at the quay"));
    expect(name.center.dy, closeTo(card.center.dy, 1));
  });

  testWidgets("a card that draws itself shows its state around its own "
      "outline", (tester) async {
    final panel = await openPage(tester);
    Color ringOf(String name) {
      final box = tester.renderObjectList<RenderDecoratedBox>(
        find.ancestor(of: find.text(name), matching: find.byType(DecoratedBox)),
      );
      return box
          .where((it) => it.position == DecorationPosition.foreground)
          .map((it) => it.decoration)
          .whereType<ShapeDecoration>()
          .map((it) => (it.shape as PresentationOutline).side.color)
          .first;
    }

    expect(ringOf("Bread at the quay").a, 0);
    await panel.tapOn(find.text("Bread at the quay"));

    expect(ringOf("Bread at the quay").a, 1);
    expect(ringOf("Fruit of the season").a, 0);
  });
}
