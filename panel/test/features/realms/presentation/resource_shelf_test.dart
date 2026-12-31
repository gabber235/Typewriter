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

  /// Has a mouse and a keyboard, so that pointing at something shows.
  void atADesk() {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
  }

  /// Opens a library of the real definitions with one book that has [tags].
  Future<PanelDriver> openOne(
    WidgetTester tester,
    List<Tag> tags, {
    bool motion = false,
  }) async {
    atADesk();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(
        content: exampleLibrary(
          tags: tags,
          books: [
            Book(
              bookId: skir.ResourceId(value: "book:one"),
              title: "Everything",
              icon: "material-symbols:book",
              color: const Color(0xff3f51b5),
              tagIds: [for (final tag in tags) tag.tagId],
            ),
          ],
        ),
      ),
      window(const Size(1600, 1000)),
    ], motion: motion);
    await panel.openSurface(exampleLibraryId);
    await panel.settle();
    return panel;
  }

  /// The names of the books that show, as a person reads them.
  List<String> shown() {
    final cards =
        find.byType(AuthoredResourceItem).evaluate().map((card) {
          final item = card.widget as AuthoredResourceItem;
          return (
            at: (card.renderObject! as RenderBox).localToGlobal(Offset.zero),
            name: item.identifier.resourceId.value.split(":").last,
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

  testWidgets("the search of the page leaves only what it finds", (
    tester,
  ) async {
    final panel = await open(tester, books);
    final field = find.descendant(
      of: find.byType(PlaceSearchField),
      matching: find.byType(EditableText),
    );

    await tester.enterText(field, "at");
    await panel.settle();
    expect(shown(), ["Atlas"]);

    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.settle();
    expect(
      SelectableScope.primaryFocusedId()?.id,
      contains("Atlas"),
      reason: "the results are the cards",
    );

    await tester.tap(find.byTooltip("Clear"));
    await panel.settle();
    expect(shown(), hasLength(books.length));

    await tester.enterText(field, "nothing like it");
    await panel.settle();
    expect(panel.shows("Nothing here matches"), isTrue);
  });

  testWidgets("a card goes where a person lets go of it, only in their own "
      "order", (tester) async {
    final panel = await open(tester, books);
    Finder card(String name) => find.byWidgetPredicate(
      (widget) =>
          widget is AuthoredResourceItem &&
          widget.identifier.resourceId.value == "book:$name",
    );
    Future<void> dragLastBeforeFirst() async {
      final names = shown();
      final drag = await tester.startGesture(
        tester.getCenter(card(names.last)),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(-30, 0));
      await tester.pump();
      await drag.moveTo(
        tester.getRect(card(names.first)).centerLeft + const Offset(20, 0),
      );
      await tester.pump();
      await drag.up();
      await panel.settle();
    }

    await dragLastBeforeFirst();
    expect(shown().take(2), ["Salt", "Zebra"]);

    await tester.tap(find.text("Your order"));
    await panel.settle();
    await tester.tap(find.text("Name").last);
    await panel.settle();
    final sorted = shown();
    await dragLastBeforeFirst();
    expect(shown(), sorted);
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

  testWidgets("a second click on a book lets it go", (tester) async {
    final panel = await open(tester, books);
    final selection = panel.world.container.read(selectionProvider.notifier);
    Future<void> click() async {
      final book = find.ancestor(
        of: find.text("Atlas", findRichText: true),
        matching: find.byType(AuthoredResourceItem),
      );
      await tester.tap(book.first);
      await tester.pump(kDoubleTapTimeout);
      await panel.settle();
      // Two clicks close to each other open it instead.
      await tester.pump(kDoubleTapTimeout);
    }

    await click();
    expect(selection.state, hasLength(1));
    await click();
    expect(selection.state, isEmpty);
  });

  testWidgets("pointing at a book, or being on it with the keyboard, shows the "
      "names of its tags", (tester) async {
    const names = [
      "Main story",
      "Side quest",
      "Village life",
      "Combat",
      "Needs voices",
      "Winter event",
      "Translated",
      "First chapter free",
      "Written together with everybody who plays",
    ];
    final tags = [for (final name in names) tag(name)];
    final panel = await openOne(tester, tags, motion: true);
    final book = find.byType(AuthoredResourceItem);
    Rect name(String name) => tester.getRect(
      find.descendant(of: book, matching: find.text(name, findRichText: true)),
    );
    void expectShown(bool shown, String when) {
      final title = name("Everything");
      for (final tag in names) {
        final place = name(tag);
        expect(
          place.height,
          shown ? greaterThan(9) : lessThan(8),
          reason: "$tag $when",
        );
        if (!shown) continue;
        expect(place.top, greaterThan(title.bottom), reason: "$tag $when");
        expect(tester.getRect(book).contains(place.topLeft), isTrue);
        expect(tester.getRect(book).contains(place.bottomRight), isTrue);
      }
    }

    expectShown(false, "at rest");
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(book));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expectShown(false, "while the mouse only passes over it");
    await panel.settle();
    expectShown(true, "with the mouse on it");
    await mouse.moveTo(Offset.zero);
    await panel.settle();
    expectShown(false, "without the mouse");

    await mouse.moveTo(tester.getCenter(book));
    await mouse.down(tester.getCenter(book));
    await mouse.up();
    await mouse.moveTo(Offset.zero);
    await tester.pump(kDoubleTapTimeout);
    await panel.settle();
    expectShown(true, "with the keyboard on it");
  });

  testWidgets("the ring of a book turns back with it", (tester) async {
    final panel = await openOne(tester, const []);
    final book = find.byType(AuthoredResourceItem);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.down(tester.getCenter(book));
    await mouse.up();
    await mouse.moveTo(Offset.zero);
    await tester.pump(kDoubleTapTimeout);
    await panel.settle();
    Future<Rect> ring() => tester.inkOf(
      tester.element(book).colors.focusRing,
      within: tester.getRect(book).inflate(12),
    );
    final before = await ring();
    await mouse.moveTo(tester.getCenter(book));
    await panel.settle();
    expect((await ring()).width, greaterThan(before.width + 4));
    await mouse.moveTo(Offset.zero);
    await panel.settle();
    expect(await ring(), before);
  });
}
