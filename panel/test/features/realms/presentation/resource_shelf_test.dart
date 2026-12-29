import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final quest = tag("Quest");
  final books = [
    for (final name in ["Zebra", "Atlas", "Mill", "Court", "Letters", "Salt"])
      Book(
        bookId: skir.ResourceId(value: "book:$name"),
        title: name,
        icon: "material-symbols:book",
        color: const Color(0xff3f51b5),
        tagIds: [if (name == "Mill") quest.tagId],
      ),
  ];

  Future<PanelDriver> open(WidgetTester tester, List<Book> books) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(
        books: books,
        tags: [quest],
        pages: [
          page("One", book: books.first),
          page("Two", book: books.first),
        ],
      ),
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface(libraryId);
    await panel.settle();
    return panel;
  }

  List<String> shown() {
    final cards =
        find.byType(ResourceFacts).evaluate().map((card) {
          final facts = card.widget as ResourceFacts;
          return (
            at: (card.renderObject! as RenderBox).localToGlobal(Offset.zero),
            name: facts.resource.value.split(":").last,
          );
        }).toList()..sort((a, b) {
          final row = a.at.dy.compareTo(b.at.dy);
          return row == 0 ? a.at.dx.compareTo(b.at.dx) : row;
        });
    return [for (final card in cards) card.name];
  }

  testWidgets("an empty section tells what it is for", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(content: exampleLibrary()),
      window(const Size(1600, 1000)),
    ]);

    await panel.openSurface(exampleLibraryId);
    await panel.settle();
    expect(panel.shows("Every story starts with a book"), isTrue);

    await panel.openSurface(exampleTagsId);
    await panel.settle();
    expect(panel.shows("Tags bring together what belongs together"), isTrue);

    final catalog = ExampleRealm.catalog;
    final settings = ExampleRealm.document.entries.values.firstWhere(
      (entry) =>
          catalog.typeDefinitionName(entry.content.configuration.definition) ==
          "Configurations",
    );
    await panel.openSurface(settings.id);
    await panel.settle();
    expect(panel.shows("Settle it once instead of everywhere"), isTrue);
  });

  testWidgets("the shelf finds by name and by tag", (tester) async {
    final panel = await open(tester, books);

    await tester.enterText(
      find.descendant(
        of: find.byType(ResourceShelf),
        matching: find.byType(EditableText),
      ),
      "at",
    );
    await panel.settle();
    expect(shown(), ["Atlas"]);

    await tester.tap(find.byTooltip("Clear"));
    await panel.settle();
    await tester.tap(find.widgetWithText(ToggleChip, "Quest"));
    await panel.settle();
    expect(shown(), ["Mill"]);
  });

  testWidgets("sorting shows another order and changes nothing", (
    tester,
  ) async {
    final panel = await open(tester, books);
    expect(shown().first, "Zebra");

    await tester.tap(find.text("Your order"));
    await panel.settle();
    await tester.tap(find.text("Name").last);
    await panel.settle();

    expect(shown(), ["Atlas", "Court", "Letters", "Mill", "Salt", "Zebra"]);
    expect(
      panel.world.requireRealm.document.relations.children[libraryId]!.first,
      books.first.bookId,
    );
  });

  testWidgets("a card grows as a whole with the text a person reads", (
    tester,
  ) async {
    await open(tester, books);
    // As a person sees it, whatever size the card thinks it has.
    double width() {
      final name = find.text("Zebra", findRichText: true).last;
      final box = tester.renderObject<RenderBox>(name);
      return box.localToGlobal(box.size.topRight(Offset.zero)).dx -
          box.localToGlobal(Offset.zero).dx;
    }

    final before = width();

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(width(), closeTo(before * 2, before * 0.04));
    expect(
      tester.getSize(find.text("Zebra", findRichText: true).last).width,
      closeTo(before, before * 0.04),
    );
  });

  testWidgets("a card tells how much is in the book", (tester) async {
    await open(tester, books);

    expect(find.text("2 pages"), findsOneWidget);
    expect(find.text("No pages yet"), findsNWidgets(5));
  });
}
