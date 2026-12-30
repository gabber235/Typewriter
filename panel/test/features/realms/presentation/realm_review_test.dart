import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The name of what the differences are of.
bool _tellsOf(String name) => find
    .descendant(of: find.byType(RealmReviewDetail), matching: find.text(name))
    .evaluate()
    .isNotEmpty;

void main() {
  final village = book("Village");
  Page page(String name) => Page(
    pageId: skir.ResourceId(value: "page:${name.replaceAll(" ", "-")}"),
    bookId: village.bookId,
    name: name,
    chapter: "",
  );
  final gone = page("Gone");

  /// The page that goes, with a line for every one of [lines].
  skir.AuthoringRecord withLines(int lines) {
    final record = realmDocument(
      books: [village],
      pages: [gone],
    ).resource(gone.pageId)!;
    return (record.toMutable()
          ..fields = [
            ...record.fields,
            skir.FieldValue(
              name: "lines",
              value: skir.DataValue.createListValue(
                items: [
                  for (var line = 0; line < lines; line++)
                    skir.ListItem(
                      id: skir.ItemId(value: "$line"),
                      value: skir.DataValue.wrapStringValue("Said $line"),
                    ),
                ],
              ),
            ),
          ])
        .toFrozen();
  }

  /// A realm in which [count] pages are new, and one with [lines] is removed.
  Future<PanelDriver> review(
    WidgetTester tester, {
    required int count,
    int lines = 1,
  }) async {
    tester.reduceMotion();
    final pages = [for (var at = 0; at < count; at++) page("Page $at")];
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [village], pages: pages),
    ]);
    panel.world.requireRealm.publication.emit(
      skir.PublicationStatus.createReady(
        candidate: skir.PublicationCandidateId(value: "candidate"),
        notices: const [],
        baseline: skir.PublicationBaseline.initial,
        changes: skir.PublicationDelta(
          first: skir.PublicationChange.wrapRootRemoved(
            skir.PublishedRoot(
              root: publicationRoot(gone.pageId.value),
              record: withLines(lines),
            ),
          ),
          additional: [
            for (final page in pages)
              skir.PublicationChange.wrapRootAdded(
                publicationRoot(page.pageId.value),
              ),
          ],
        ),
      ),
    );
    await panel.settle();
    // Nothing in the panel has the keyboard yet.
    await panel.pressShifted(LogicalKeyboardKey.keyP);
    return panel;
  }

  testWidgets("of a thousand changes and five hundred fields only what is in "
      "view gets built", (tester) async {
    final panel = await review(tester, count: 1000, lines: 500);
    final rows = find.descendant(
      of: find.byType(SliverReviewOutline),
      matching: find.byType(Pressable),
    );

    expect(panel.shows("1001 changes ready to publish"), isTrue);
    expect(rows.evaluate(), hasLength(inInclusiveRange(5, 60)));
    expect(panel.shows("Page 999"), isFalse);

    await tester.enterText(find.byType(EditableText), "gone");
    await panel.press(LogicalKeyboardKey.arrowDown);

    expect(find.textContaining("Said 0"), findsOne);
    expect(
      find.byType(ValueChange).evaluate(),
      hasLength(inInclusiveRange(5, 200)),
    );
    expect(find.textContaining("Said 499"), findsNothing);
  });

  testWidgets("a person goes through a large review without leaving its "
      "search", (tester) async {
    final panel = await review(tester, count: 40);
    bool searches() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditorTextField>() !=
        null;
    expect(searches(), isTrue);
    expect(_tellsOf("Village"), isTrue);

    await panel.press(LogicalKeyboardKey.arrowDown);
    expect(_tellsOf("Page 0"), isTrue);

    // Far enough to leave what was in view at first.
    for (var at = 0; at < 35; at++) {
      await panel.press(LogicalKeyboardKey.arrowDown);
    }
    expect(_tellsOf("Page 35"), isTrue);
    expect(
      find.descendant(
        of: find.byType(SliverReviewOutline),
        matching: find.text("Page 35").hitTestable(),
      ),
      findsOne,
    );

    await tester.enterText(find.byType(EditableText), "page 7");
    await panel.settle();
    await panel.press(LogicalKeyboardKey.arrowDown);
    expect(_tellsOf("Page 7"), isTrue);
    expect(searches(), isTrue);

    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.path, contains(page("Page 7").pageId.value));
    expect(find.byType(RealmReviewBrowser), findsNothing);
  });

  testWidgets("holding the key that opens a review does nothing in it", (
    tester,
  ) async {
    final panel = await review(tester, count: 40);
    final page = find.descendant(
      of: find.byType(SliverReviewOutline),
      matching: find.text("Page 0"),
    );
    // Out of the search first, and then out of the review.
    await panel.press(LogicalKeyboardKey.escape);
    await panel.press(LogicalKeyboardKey.escape);
    expect(find.byType(RealmReviewBrowser), findsNothing);
    Focus.of(tester.element(find.textContaining("41 changes").first))
        .requestFocus();
    await panel.settle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await panel.settle();
    expect(find.byType(RealmReviewBrowser), findsOne);
    expect(page, findsOne);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await panel.settle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);

    expect(page, findsOne);
  });
}
