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
  skir.ResourceId named(String name) => ExampleRealm.conformance.content.named
      .firstWhere((it) => it.$1.endsWith(": $name"))
      .$2;
  final page = named("Everything the extension adds");

  Future<PanelDriver> openPage(
    WidgetTester tester, {
    void Function(AuthoringEdit edit)? change,
    // The font of tests is so wide that a name would be cut at full size.
    double textScale = 0.7,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final edit = AuthoringEdit.fromDocument(document);
    change?.call(edit);
    final panel = await tester.pumpPanel(
      [
        signedIn(ada, organization: acme),
        exampleRealm(
          definitions: ExampleRealm.conformance,
          content: edit.toDocument(),
        ),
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
    expect(_on("Fish of the day", "Cod and herring"), findsOne);
    expect(_on("Boats by the hour", "Boat Rental"), findsOne);
    expect(_on("Fruit of the season", "Market Stall"), findsNothing);
  });

  testWidgets("a name written for the game is shown as people read it, also by "
      "a type that draws itself", (tester) async {
    final panel = await openPage(tester);

    expect(panel.shows("Holds what lies on it"), isTrue);
    expect(find.textContaining("holds_what"), findsNothing);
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

  testWidgets("a name that is cut can be read by pointing at any part of the "
      "card", (tester) async {
    const name =
        "The very best bread of the whole quay and of all the villages";
    await openPage(
      tester,
      change: (edit) => edit.set(
        skir.ValueLocation(
          resource: named("Bread at the quay"),
          path: editorRootPath.field("name"),
        ),
        skir.DataValue.wrapStringValue(name),
      ),
    );

    expect(find.byTooltip(name), findsOne);
    expect(
      tester.getSize(find.byTooltip(name)),
      tester.getSize(
        find.ancestor(
          of: _on("Fish of the day", "2 days"),
          matching: find.byType(ResourceCardFrame),
        ),
      ),
    );
    expect(find.byTooltip("Fish of the day"), findsNothing);
  });

  testWidgets("a card keeps to its place however small that is", (
    tester,
  ) async {
    await openPage(
      tester,
      change: (edit) => edit
        ..resizeGraphPlacement(named("To the lighthouse"), 1, 1)
        ..resizeGraphPlacement(named("Bread at the quay"), 1, 1),
    );

    // Nothing reported that it does not fit, and the words are there to read.
    expect(find.byTooltip("To the lighthouse"), findsOne);
    expect(find.byTooltip("Bread at the quay"), findsOne);
  });

  for (final height in [1, 3]) {
    testWidgets("words lie on every card of $height high as on a card of the "
        "panel", (tester) async {
      const cards = ["Bread at the quay", "To the lighthouse"];
      final panel = await openPage(
        tester,
        textScale: 1,
        change: (edit) {
          for (final (index, name) in ["says_it_once", ...cards].indexed) {
            edit
              ..moveGraphPlacement(named(name), index * 12, 20)
              ..resizeGraphPlacement(named(name), 10, height);
          }
        },
      );
      ({Offset at, double? size, Size card}) title(String name) {
        final words = find.text(name);
        final card = find.ancestor(
          of: words,
          matching: find.byType(ResourceCardFrame),
        );
        return (
          at: tester.getTopLeft(words) - tester.getTopLeft(card),
          card: tester.getSize(card),
          size: tester.widget<Text>(words).style?.fontSize,
        );
      }

      final own = title("says_it_once".readable);
      for (final card in cards) {
        final (:at, :size, card: all) = title(card);
        expect(all, own.card, reason: "$card $height");
        expect(at.dx, closeTo(own.at.dx, 0.1), reason: "$card $height");
        expect(at.dy, closeTo(own.at.dy, 1.5), reason: "$card $height");
        expect(size, own.size, reason: "$card $height");
      }
      expect(panel.shows(cards.first), isTrue);
    });
  }

  testWidgets("a card with large words leaves out a summary that has no room, "
      "and keeps its name in the middle", (tester) async {
    await openPage(
      tester,
      textScale: 2,
      change: (edit) => edit.set(
        skir.ValueLocation(
          resource: named("Bread at the quay"),
          path: editorRootPath.field("name"),
        ),
        skir.DataValue.wrapStringValue("Rye"),
      ),
    );

    final card = tester.getRect(
      find.ancestor(
        of: find.text("Rye"),
        matching: find.byType(ResourceCardFrame),
      ),
    );
    expect(_on("Rye", "4 coins"), findsNothing);
    final name = tester.getRect(find.text("Rye"));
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
          .map((it) => it.decoration)
          .whereType<ShapeDecoration>()
          .map((it) => it.shape)
          .whereType<PresentationOutline>()
          .firstWhere((it) => it.side.width > 0)
          .side
          .color;
    }

    expect(ringOf("Bread at the quay").a, 0);
    await panel.tapOn(find.text("Bread at the quay"));

    expect(ringOf("Bread at the quay").a, 1);
    expect(ringOf("Fruit of the season").a, 0);
  });
}
