import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("ownership follows the declared endpoint direction", () {
    final document = _document;

    expect(document.relations.ownerPath(_pageId).owners, [
      _firstBookId,
      libraryId,
      realmRootId,
    ]);
    expect(document.relations.ownedBy(_firstBookId), [_pageId]);
  });

  test("a resource two owners hold reads as unowned and shows only itself", () {
    final document = _document;
    final ambiguous = document.copyWith(
      links: [
        ...document.links,
        skir.LinkProjection(
          contract: skir.RelationId(value: bookPagesRelation),
          first: _secondBookId,
          second: _pageId,
          firstLocation: skir.ValuePath(
            segments: [skir.PathSegment.createField(name: "pages")],
          ),
          secondLocation: skir.ValuePath(
            segments: [skir.PathSegment.createField(name: "book")],
          ),
        ),
      ],
    );

    expect(
      ambiguous.relations.ownerPath(_pageId),
      const AuthoringOwnershipPath(owners: []),
    );
  });

  test("ownership keeps diagnostics local to touched resources", () {
    final document = _document;
    final missing = skir.ResourceId(value: "page:missing");
    final invalid = document.copyWith(
      links: [
        ...document.links,
        skir.LinkProjection(
          contract: skir.RelationId(value: bookPagesRelation),
          first: _secondBookId,
          second: missing,
          firstLocation: skir.ValuePath(
            segments: [skir.PathSegment.createField(name: "pages")],
          ),
          secondLocation: null,
        ),
      ],
    );

    expect(invalid.relations.ownerPath(_pageId).problem, isNull);
    expect(
      invalid.relations.ownerPath(missing).problem,
      contains("references an absent resource"),
    );
  });
}

final _firstBookId = skir.ResourceId(value: "book:first");
final _secondBookId = skir.ResourceId(value: "book:second");
final _pageId = skir.ResourceId(value: "page:owned");

final _document = realmDocument(
  books: [
    Book(
      bookId: _firstBookId,
      title: "First",
      icon: "mdi:book",
      color: Colors.blue,
      tagIds: const [],
    ),
    Book(
      bookId: _secondBookId,
      title: "Second",
      icon: "mdi:book",
      color: Colors.red,
      tagIds: const [],
    ),
  ],
  pages: [
    Page(
      pageId: _pageId,
      bookId: _firstBookId,
      name: "Owned",
      chapter: "",
      priority: 0,
    ),
  ],
);
