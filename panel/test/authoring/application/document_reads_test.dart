import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final atlas = book("Atlas");
  final quay = Page(
    pageId: skir.ResourceId(value: "page:quay"),
    name: "Quay",
    bookId: atlas.bookId,
  );
  final cave = Page(
    pageId: skir.ResourceId(value: "page:cave"),
    name: "Cave",
    bookId: atlas.bookId,
  );
  final document = realmDocument(books: [atlas], pages: [quay, cave]);

  AuthoringDocument renamed(Page page, String name) {
    final edit = AuthoringEdit.fromDocument(document)
      ..set(
        skir.ValueLocation(
          resource: page.pageId,
          path: document.namePathOf(page.pageId)!,
        ),
        skir.DataValue.wrapStringValue(name),
      );
    return edit.toDocument();
  }

  /// Whether who reads [read] of the document can stay as it is once the
  /// document is [next].
  bool stays(
    Object? Function(AuthoringDocument document) read,
    AuthoringDocument next,
  ) {
    final reads = RememberedReads(document);
    read(document.rememberedBy(reads, () => reads.now));
    return reads.follow(next);
  }

  for (final (what, read) in <(String, Object? Function(AuthoringDocument))>[
    ("a resource", (it) => it.resource(quay.pageId)),
    ("its entry", (it) => it.entries[quay.pageId]),
    ("its appearance", (it) => it.appearanceOf(quay.pageId)),
    (
      "its name",
      (it) => it.read(
        skir.ValueLocation(
          resource: quay.pageId,
          path: it.namePathOf(quay.pageId)!,
        ),
      ),
    ),
    (
      "an answer about it",
      (it) => it.answer(#look, (it) => it.appearanceOf(quay.pageId)?.name),
    ),
  ]) {
    test("$what changes with the resource and with no other", () {
      expect(stays(read, renamed(quay, "Pier")), isFalse);
      expect(stays(read, renamed(cave, "Grotto")), isTrue);
    });
  }

  for (final (what, read) in <(String, Object? Function(AuthoringDocument))>[
    ("the type", (it) => it.configurationOf(quay.pageId)),
    ("the place", (it) => it.surfaceTrail(quay.pageId)),
    ("the root", (it) => it.realmRoot),
    ("which resources there are", (it) => it.entries.keys.length),
  ]) {
    test("$what stays when a name changes", () {
      expect(stays(read, renamed(quay, "Pier")), isTrue);
    });
  }

  test("all entries change with any of them", () {
    bool read(AuthoringDocument it) =>
        it.entries.values.every((entry) => entry.id.value.isNotEmpty);
    expect(stays(read, renamed(cave, "Grotto")), isFalse);
  });

  test("what is asked later is answered by the document of then", () {
    final reads = RememberedReads(document);
    final read = document.rememberedBy(reads, () => reads.now);
    final next = renamed(quay, "Pier");

    expect(reads.follow(next), isTrue);
    expect(read.appearanceOf(quay.pageId)?.name, "Pier");
    expect(read.untracked, same(next));
  });
}
