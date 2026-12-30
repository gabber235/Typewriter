import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final village = book("Village");
  final court = book("Court");
  Page page(String name, Book book, {String chapter = ""}) => Page(
    pageId: skir.ResourceId(value: "page:$name"),
    bookId: book.bookId,
    name: name,
    chapter: chapter,
  );
  final market = page("Market", village);
  final harbour = page("Harbour", village);
  final throne = page("Throne", court);
  final gone = page("Gone", court);
  AuthoringDocument documentOf(List<Page> pages) =>
      realmDocument(books: [village, court], pages: pages);
  final now = documentOf([market, harbour, throne]);
  final before = documentOf([page("Market", village, chapter: "act1"), gone]);
  RealmChangesFinding finding(
    skir.DiagnosticSeverity severity,
    skir.ResourceId resource,
  ) => RealmChangesFinding(
    ResourceIssue(
      current: true,
      diagnostic: PortablePresentationDiagnostic(
        code: "check",
        message: "Nobody can reach it",
        severity: severity,
        targets: [PortableDiagnosticTarget.value(resource.whole)],
      ),
    ),
  );
  ReviewedResource published(Page page, ReviewedKind kind) => ReviewedResource(
    id: page.pageId,
    kind: kind,
    published: skir.PublishedRoot(
      root: skir.CompilationRoot(
        projection: skir.CompilationProjectionId(value: "test"),
        resource: page.pageId,
      ),
      record: before.resource(page.pageId)!,
    ),
  );
  final review = RealmReview(
    document: now,
    resources: [
      ReviewedResource(id: throne.pageId, kind: ReviewedKind.added),
      published(gone, ReviewedKind.removed),
      published(market, ReviewedKind.changed),
      ReviewedResource(
        id: harbour.pageId,
        kind: ReviewedKind.added,
        findings: [finding(skir.DiagnosticSeverity.warning, harbour.pageId)],
      ),
    ],
  );
  List<String> shown(ReviewView view) => [
    for (final line in review.outline(view))
      switch (line) {
        ReviewHeadingLine(:final title) => "$title:",
        ReviewGapLine() => "",
        ReviewPlaceLine(:final place, :final depth) =>
          "${"  " * depth}${review.labelOf(place!)}/",
        ReviewedLine(:final reviewed, :final depth) =>
          "${"  " * depth}${review.labelOf(reviewed.id)}",
      },
  ];

  test("what needs a look comes first, then every book in its order", () {
    expect(shown(const ReviewView()), [
      "Look at these:",
      "Harbour",
      "",
      "Village/",
      "  Market",
      "Court/",
      "  Throne",
      "  Gone",
    ]);
  });

  test("searching looks in names, places and values", () {
    expect(shown(const ReviewView(typed: "act1")), ["Village/", "  Market"]);
    expect(shown(const ReviewView(typed: "court gone")), ["Court/", "  Gone"]);
    expect(shown(const ReviewView(typed: "nowhere")), isEmpty);
  });

  test("one kind can be left", () {
    expect(shown(const ReviewView(focus: ReviewFocus.concerns)), [
      "Look at these:",
      "Harbour",
    ]);
    expect(shown(const ReviewView(focus: ReviewFocus.removed)), [
      "Court/",
      "  Gone",
    ]);
  });

  test("a closed book hides what is in it", () {
    expect(
      shown(ReviewView(folded: {village.bookId})),
      containsAllInOrder(["Village/", "Court/", "  Throne"]),
    );
    expect(
      shown(ReviewView(folded: {village.bookId})),
      isNot(contains("  Market")),
    );
  });

  test("something new tells its fields, but not the owner it has", () {
    final fields = review
        .differencesOf(review.resources.first)
        .map((it) => it.names.join(", "));

    expect(fields, contains("Name"));
    expect(fields, isNot(contains("Book")));
    // Nobody filled it in.
    expect(fields, isNot(contains("Chapter")));
  });
}
