import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("a canvas shows its cards where they stand", () {
    final document = ExampleRealm.document;
    final quest = ExampleRealm.named
        .firstWhere((it) => it.$1.endsWith(": Quest"))
        .$2;
    final sketch = SurfaceSketch.of(document, exampleTagsId, chosen: [quest])!;
    final cards = (sketch as CanvasSketch).cards;
    final at = document.resource(quest)!.graphRect(document.catalog)!;

    expect(cards, hasLength(document.relations.ownedBy(exampleTagsId).length));
    expect(
      cards.singleWhere((it) => it.mark.chosen).at.topLeft,
      Offset(at.x.toDouble(), at.y.toDouble()),
    );
  });

  test("a timeline shows a row of blocks for each track", () {
    final ending = scene(
      "Ending",
      tracks: [
        track("Camera", cues: [cue("Pan", from: 10, to: 40)]),
        track("Words"),
        track("Sound", cues: [moment("Bell", at: 25)]),
      ],
    );
    final sketch = SurfaceSketch.of(
      realmDocument(scenes: [ending]),
      ending.sceneId,
    )!;
    expect(
      [
        for (final row in (sketch as TimelineSketch).rows)
          [for (final block in row) (block.from, block.to)],
      ],
      [
        [(10, 40)],
        <(int, int)>[],
        [(25, 25)],
      ],
    );
  });

  test("a grid shows its cards, and an empty one shows nothing", () {
    final books = [book("Atlas"), book("Zebra")];
    final sketch = SurfaceSketch.of(realmDocument(books: books), libraryId)!;
    expect((sketch as GridSketch).cards, hasLength(2));
    expect(SurfaceSketch.of(realmDocument(), libraryId), isNull);
  });

  test("a list shows a line for each, in the order of the list", () {
    final sketch = SurfaceSketch.of(
      realmDocument(
        books: [book("A very long name of a book"), book("Zebra")],
        catalog: libraryCatalog(booksLayout: skir.ResourcesLayout.list),
      ),
      libraryId,
    )!;
    final [first, second] = (sketch as LinesSketch).lines;
    expect(first.name, greaterThan(second.name));
  });

  test("what only has a form shows its fields as lines", () {
    LinesSketch formOf(String name) {
      final named = tag(name);
      return SurfaceSketch.of(realmDocument(tags: [named]), named.tagId)!
          as LinesSketch;
    }

    final short = formOf("Oar").lines;
    final long = formOf("The lamp of the old lighthouse").lines;
    expect(short, hasLength(long.length));
    expect(short, isNot(long));
    expect(short.map((it) => it.name), long.map((it) => it.name));
  });
}
