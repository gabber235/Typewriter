import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The book as one line per name, two spaces for each level.
String tree(AuthoringDocument document, Book book, {String? filter}) {
  final outline = outlineOf(document, book);
  return [
    for (final item
        in filter == null ? outline.lines((_) => true) : outline.found(filter))
      "${"  " * item.depth}${item.name}${item is OutlineFolder ? "/" : ""}",
  ].join("\n");
}

ResourceOutline outlineOf(AuthoringDocument document, Book book) =>
    ResourceOutline.of(document, OutlineShape.of(document, book.bookId)!);

void main() {
  final atlas = book("Atlas");

  /// A book with a page for each of [paths], such as `Act 1.Harbour/Quay`.
  AuthoringDocument pages(List<String> paths) => realmDocument(
    books: [atlas],
    pages: [
      for (final path in paths)
        Page(
          pageId: skir.ResourceId(value: "page:${path.split("/").last}"),
          name: path.split("/").last,
          chapter: path.contains("/") ? path.split("/").first : "",
          bookId: atlas.bookId,
        ),
    ],
  );

  OutlineItem item(ResourceOutline outline, String name) =>
      outline.lines((_) => true).singleWhere((it) => it.name == name);

  AuthoringDocument apply(AuthoringDocument document, OutlineChange change) {
    final shape = OutlineShape.of(document, atlas.bookId)!;
    final edit = AuthoringEdit.fromDocument(document);
    for (final MapEntry(:key, :value) in change.folders.entries) {
      edit.setPayload(
        skir.ValueLocation(resource: key, path: shape.folder),
        skir.DataValue.wrapStringValue(value),
      );
    }
    for (final place in change.places) {
      edit.move(shape.owner, place.item, place.after);
    }
    return edit.toDocument();
  }

  /// The tree after [names] moved into [folder], before [before] or at the end.
  String moved(
    AuthoringDocument document,
    List<String> names,
    String folder, {
    String? before,
  }) {
    final outline = outlineOf(document, atlas);
    final change = outline.move(
      [for (final name in names) item(outline, name)],
      OutlineSpot(
        folder,
        before: before == null ? null : item(outline, before),
      ),
    );
    return change == null ? "unchanged" : tree(apply(document, change), atlas);
  }

  final story = pages([
    "Start",
    "Act 2/Storm",
    "Act 1/Quay",
    "Act 2.Cave/Echo",
    "Act 1.Lighthouse/Lamp",
    "Act 1/Market",
    "End",
  ]);

  test("the place of a page is its book and the chapters above it", () {
    final document = pages(["Act 1.Harbour/Quay", "Coins"]);
    List<String> placeOf(String page) =>
        document.placeOf(skir.ResourceId(value: "page:$page"));

    expect(placeOf("Quay"), ["Atlas", "Act 1", "Harbour"]);
    expect(placeOf("Coins"), ["Atlas"]);
    expect(document.placeOf(atlas.bookId), isEmpty);
  });

  test("folders stand where their first page stands in the book", () {
    expect(tree(story, atlas), """
Start
Act 2/
  Storm
  Cave/
    Echo
Act 1/
  Quay
  Lighthouse/
    Lamp
  Market
End""");
  });

  test("a closed folder hides all that is in it", () {
    final outline = outlineOf(story, atlas);
    expect(
      outline.lines((folder) => folder.name != "Act 1").map((it) => it.name),
      ["Start", "Act 2", "Storm", "Cave", "Echo", "Act 1", "End"],
    );
  });

  group("the filter", () {
    test("keeps the folders around what it finds", () {
      expect(tree(story, atlas, filter: "LAM"), """
Act 1/
  Lighthouse/
    Lamp""");
    });

    test("shows all of a folder it finds", () {
      expect(tree(story, atlas, filter: "act 2"), """
Act 2/
  Storm
  Cave/
    Echo""");
    });

    test("finds nothing without leaving empty folders", () {
      expect(tree(story, atlas, filter: "dragon"), "");
    });
  });

  group("moving", () {
    test("puts a page before another one", () {
      expect(moved(story, ["End"], "Act 1", before: "Lighthouse"), """
Start
Act 2/
  Storm
  Cave/
    Echo
Act 1/
  Quay
  End
  Lighthouse/
    Lamp
  Market""");
    });

    test("leaves a folder where it is when its first page goes", () {
      expect(moved(story, ["Storm"], ""), """
Start
Act 2/
  Cave/
    Echo
Act 1/
  Quay
  Lighthouse/
    Lamp
  Market
End
Storm""");
      expect(moved(story, ["Quay"], "Act 1"), """
Start
Act 2/
  Storm
  Cave/
    Echo
Act 1/
  Lighthouse/
    Lamp
  Market
  Quay
End""");
    });

    test("takes a folder along with all that is in it", () {
      expect(moved(story, ["Act 1"], "Act 2.Cave", before: "Echo"), """
Start
Act 2/
  Storm
  Cave/
    Act 1/
      Quay
      Lighthouse/
        Lamp
      Market
    Echo
End""");
    });

    test("puts several in one place, in the order of the book", () {
      expect(moved(story, ["End", "Cave", "Echo", "Start"], "Act 1"), """
Act 2/
  Storm
Act 1/
  Quay
  Lighthouse/
    Lamp
  Market
  Start
  Cave/
    Echo
  End""");
    });

    test("never puts a folder in itself, and leaves what stays alone", () {
      expect(moved(story, ["Act 2"], "Act 2.Cave"), "unchanged");
      expect(moved(story, ["Start"], "", before: "Act 2"), "unchanged");
      expect(moved(story, ["Start"], "", before: "Start"), "unchanged");
    });

    test("writes only the places that change", () {
      final outline = outlineOf(story, atlas);
      final change = outline.move([
        item(outline, "End"),
      ], OutlineSpot("", before: item(outline, "Start")))!;
      expect(change.places, hasLength(1));
      expect(change.folders, isEmpty);
    });
  });

  test("a renamed folder takes its folders along and joins its namesake", () {
    final outline = outlineOf(story, atlas);
    final act = outline.byPath["Act 1"]!;
    expect(outline.rename(act, "A.B"), isNull);
    expect(tree(apply(story, outline.rename(act, "Act 2")!), atlas), """
Start
Act 2/
  Storm
  Quay
  Cave/
    Echo
  Lighthouse/
    Lamp
  Market
End""");
  });

  test("a book of the engine is a tree in the creator's own order", () {
    final document = exampleLibrary(
      books: [atlas],
      pages: [
        for (final (name, chapter) in const [("Quay", "Act"), ("Arrival", "")])
          Page(
            pageId: skir.ResourceId(value: "page:$name"),
            name: name,
            chapter: chapter,
            bookId: atlas.bookId,
          ),
      ],
    );
    expect(tree(document, atlas), """
Act/
  Quay
Arrival""");
  });

  test("a page and a book tell which field holds their name", () {
    expect(
      story.namePathOf(skir.ResourceId(value: "page:Storm")),
      editorRootPath.field("name"),
    );
    expect(story.namePathOf(atlas.bookId), editorRootPath.field("title"));
    final real = ExampleRealm.document;
    final page = ExampleRealm.named
        .firstWhere((it) => it.$1.startsWith("Sequence"))
        .$2;
    expect(real.namePathOf(page), editorRootPath.field("name"));
  });
}
