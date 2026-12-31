import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final route = skir.ResourceId(value: "book:route");
  final intro = skir.ResourceId(value: "page:route");

  /// The Book "Route" holding the page "Intro".
  final library = [
    signedIn(ada, organization: acme),
    realm(
      books: [
        Book(
          bookId: route,
          title: "Route",
          icon: "mdi:book",
          color: Colors.blue,
        ),
      ],
      pages: [Page(pageId: intro, bookId: route, name: "Intro")],
    ),
  ];

  testWidgets("a page shows its workspace beside its Book's outline", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      ...library,
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface(intro);

    expect(semanticsButtons("Route").isNotEmpty, isTrue);
    expect(semanticsButtons("Intro").isNotEmpty, isTrue);
    expect(panel.field("name").value, "Intro");
    expect(
      panel.item("Route").rect.right,
      lessThanOrEqualTo(panel.field("name").rect.left),
      reason: "the outline sits beside the page's workspace",
    );
  });

  testWidgets(
    "a Book without a workspace shows its inspector in the main area",
    (tester) async {
      final panel = await tester.pumpPanel([
        ...library,
        window(const Size(1600, 1000)),
      ]);
      await panel.openSurface(route);

      expect(semanticsButtons("Route").isNotEmpty, isTrue);
      expect(panel.field("title").value, "Route");
      expect(panel.shows("New page"), isTrue);
      expect(panel.inspector.isOpen, isFalse);
    },
  );

  testWidgets("going to another resource brings its page in like any other", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      ...library,
      window(const Size(1600, 1000)),
    ], motion: true);
    await panel.openSurface(route);

    unawaited(
      panel.container
          .read(realmSurfaceNavigationProvider)
          .open(panel.world.requireRealm.scope, intro),
    );
    var both = 0;
    for (var frame = 0; frame < 50; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(ResourceSurface).evaluate().length == 2) both++;
    }

    expect(both, greaterThan(10));
    expect(find.byType(ResourceSurface), findsOneWidget);
    expect(panel.field("name").value, "Intro");
  });

  testWidgets("a phone opens the outline of a book from its menu", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      ...library,
      window(const Size(420, 900)),
    ]);
    await panel.openSurface(intro);
    expect(semanticsButtons("Intro").isNotEmpty, isFalse);

    await panel.tapOn(find.tooltip("Open navigation"));

    expect(semanticsButtons("Route").isNotEmpty, isTrue);
    expect(semanticsButtons("Intro").isNotEmpty, isTrue);
  });

  testWidgets("the creation shortcut rests while a field is typed in", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      ...library,
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface(route);
    await panel.tapOn(
      find.byWidgetPredicate(
        (it) => it is EditableText && it.controller.text == "Route",
      ),
    );
    await panel.press(LogicalKeyboardKey.keyN);
    expect(panel.working.relations.children[route], hasLength(1));

    await panel.press(LogicalKeyboardKey.escape);
    await panel.press(LogicalKeyboardKey.keyN);

    expect(panel.working.relations.children[route], hasLength(2));
  });

  testWidgets("a section has no outline and offers to create its members", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      ...library,
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface(libraryId);

    expect(panel.shows("New book"), isTrue);
    expect(semanticsButtons("Intro").isNotEmpty, isFalse);
  });

  for (final (section, id) in [("Library", libraryId), ("Tags", taxonomyId)]) {
    testWidgets("a screen reader opens $section from the realm sidebar", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        ...library,
        window(const Size(1600, 1000)),
      ]);

      await panel.activateWithScreenReader(section);

      await panel.eventually(
        () => expect(
          panel.path,
          "/organization/acme/realm/main/resource/${id.value}",
        ),
      );
    });
  }

  testWidgets("a surface that opens behind search leaves typing in search", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      ...library,
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface(route);
    // Search opens before the realm's new navigator pushes Library, which it
    // does a frame later, once its guards ran.
    await panel.activateWithScreenReader("Library", settle: false);
    await panel.pressPrimary(LogicalKeyboardKey.keyK);

    expect(panel.routedResource, libraryId.value);
    expect(panel.queryBar.isFocused, isTrue, reason: "search keeps focus");
    await panel.queryBar.type("Route");
    expect(panel.queryBar.text, "Route");
  });
}
