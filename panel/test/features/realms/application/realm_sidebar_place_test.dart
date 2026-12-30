import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final atlas = skir.ResourceId(value: "book:atlas");
  final zebra = skir.ResourceId(value: "book:zebra");
  final intro = skir.ResourceId(value: "page:intro");
  final outro = skir.ResourceId(value: "page:outro");
  final books = [
    Book(bookId: zebra, title: "Zebra", icon: "mdi:book", color: Colors.blue),
    Book(bookId: atlas, title: "Atlas", icon: "mdi:book", color: Colors.blue),
  ];
  final pages = [
    Page(pageId: outro, bookId: atlas, name: "Outro"),
    Page(pageId: intro, bookId: atlas, name: "Intro"),
  ];

  testWidgets("the sidebar goes into a book and knows the way back", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: books, pages: pages),
    ]);
    final place = realmSidebarPlaceProvider(panel.world.requireRealm.scope);
    RealmSidebarPlace? shown() => panel.container.read(place);

    for (final section in [libraryId, taxonomyId]) {
      await panel.openSurface(section);
      expect(shown(), const RealmSidebarPlace(), reason: "$section");
    }
    for (final inside in [atlas, outro]) {
      await panel.openSurface(inside);
      expect(
        shown(),
        RealmSidebarPlace(navigator: atlas, owner: libraryId),
        reason: "$inside",
      );
    }
  });
}
