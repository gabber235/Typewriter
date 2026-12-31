import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final route = book("Route");
  final intro = page("Intro", book: route, chapter: "Act 1.Harbour");
  final outro = page("Outro", book: route);

  Future<PanelDriver> open(WidgetTester tester, {Size? size}) =>
      tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(books: [route], pages: [intro, outro]),
        window(size ?? const Size(1600, 1000)),
      ]);

  String? place(PanelDriver panel) => panel.world.container
      .read(routedResourceProvider(panel.world.requireRealm.scope))
      ?.value;

  testWidgets("a person goes back, forward and up with the keyboard", (
    tester,
  ) async {
    final panel = await open(tester);
    await panel.openSurface(intro.pageId);
    await panel.settle();
    await panel.openSurface(outro.pageId);
    await panel.settle();

    await panel.press(LogicalKeyboardKey.bracketLeft);
    expect(place(panel), intro.pageId.value);
    await panel.press(LogicalKeyboardKey.bracketRight);
    expect(place(panel), outro.pageId.value);
    await panel.press(LogicalKeyboardKey.keyU);
    expect(place(panel), route.bookId.value);
  });

  testWidgets("the trail tells the book and the chapters of a page", (
    tester,
  ) async {
    final panel = await open(tester);
    await panel.openSurface(intro.pageId);
    await panel.settle();

    final trail = find.byType(PlaceTrail);
    for (final step in ["Library", "Route", "Act 1", "Harbour", "Intro"]) {
      expect(
        find.descendant(of: trail, matching: find.text(step)),
        findsOneWidget,
        reason: step,
      );
    }
  });

  testWidgets("the problems of a place stand clear of what can be made there", (
    tester,
  ) async {
    final (_, opened) = ExampleRealm.named.firstWhere(
      (it) => it.$1.startsWith("Book: "),
    );
    final document =
        (AuthoringEdit.fromDocument(ExampleRealm.document)..set(
              authoredFieldLocation(opened, ["name"]),
              skir.DataValue.wrapStringValue(""),
            ))
            .toDocument();
    final panel = await tester.pumpPanel(
      [
        signedIn(ada, organization: acme),
        exampleRealm(content: document),
        window(const Size(1440, 900)),
      ],
      at: PanelLocation.route(
        const RealmRouteTree().surface(
          AuthoringScope(
            organizationId: acme.organizationId,
            realmId: skir.recordId("realm_instance:main"),
          ),
          document.open(opened),
        ),
      ),
    );
    await panel.settle();

    final extras = find.byType(PlaceExtras);
    final count = tester.getRect(
      find.descendant(of: extras, matching: find.byType(ResourceIssueBadge)),
    );
    expect(count.width, greaterThan(0));
    final buttons = find.descendant(of: extras, matching: find.byType(Button));
    expect(buttons, findsWidgets);
    expect(
      tester.getRect(buttons.first).left - count.right,
      greaterThanOrEqualTo(8),
    );
  });

  testWidgets("a trail without room folds its middle into a menu", (
    tester,
  ) async {
    final names = [for (var index = 0; index < 12; index++) "Chapter $index"];
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: SizedBox(
            width: 420,
            child: PlaceTrail(
              steps: [for (final name in names) PlaceStep(name)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(names.first), findsOneWidget);
    expect(find.text(names.last), findsOneWidget);
    expect(find.text(names[5]), findsNothing);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text(names[5]), findsOneWidget);
  });

  testWidgets("a trail with little room keeps the open place", (tester) async {
    await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(
        Center(
          child: SizedBox(
            width: 180,
            child: PlaceTrail(
              steps: [
                PlaceStep("Library"),
                PlaceStep("The lost village"),
                PlaceStep("Arrival"),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Arrival"), findsOneWidget);
    expect(find.text("Library"), findsNothing);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text("Library"), findsOneWidget);
  });

  testWidgets("what was open before is one choice away", (tester) async {
    final panel = await open(tester);
    await panel.openSurface(intro.pageId);
    await panel.settle();
    await panel.openSurface(route.bookId);
    await panel.settle();

    await panel.press(LogicalKeyboardKey.keyE);
    await panel.press(LogicalKeyboardKey.enter);

    expect(place(panel), intro.pageId.value);
  });
}
