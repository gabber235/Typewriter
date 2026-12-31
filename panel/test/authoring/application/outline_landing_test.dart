import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final atlas = book("Atlas");
  Page at(String chapter, String name) => Page(
    pageId: skir.ResourceId(value: "page:$name"),
    name: name,
    chapter: chapter,
    bookId: atlas.bookId,
  );
  final document = realmDocument(
    books: [atlas],
    pages: [
      at("", "Start"),
      at("Act", "Quay"),
      at("Act.Cave", "Echo"),
      at("", "End"),
    ],
  );
  final outline = ResourceOutline.of(
    document,
    OutlineShape.of(document, atlas.bookId)!,
  );

  /// 0 Start, 1 Act, 2 Quay, 3 Cave, 4 Echo, 5 End.
  final lines = outline.lines((_) => true);

  /// The landing as `line 3 at 1 in Act before Cave`.
  String landing(double y, int depth, {bool filtered = false}) {
    final landing = OutlineLanding.at(
      lines,
      y: y,
      depth: depth,
      filtered: filtered,
    );
    if (landing == null) return "nowhere";
    final spot = landing.spot;
    if (landing.into case final folder?) return "into ${folder.path}";
    final before = spot.before == null
        ? "at the end"
        : "before ${spot.before!.name}";
    return "line ${landing.gap} at ${landing.depth} in "
        "${spot.folder.isEmpty ? "the book" : spot.folder} $before";
  }

  test("the halves of a page are the places before and after it", () {
    expect(landing(2.2, 1), "line 2 at 1 in Act before Quay");
    expect(landing(2.8, 1), "line 3 at 1 in Act before Cave");
  });

  test("the middle of a folder takes something in, its edges do not", () {
    expect(landing(3.5, 1), "into Act.Cave");
    expect(landing(3.1, 1), "line 3 at 1 in Act before Cave");
    expect(landing(3.9, 0), "line 4 at 2 in Act.Cave before Echo");
  });

  test("how far in the pointer is tells which folder ends", () {
    expect(landing(4.9, 7), "line 5 at 2 in Act.Cave at the end");
    expect(landing(4.9, 1), "line 5 at 1 in Act at the end");
    expect(landing(4.9, 0), "line 5 at 0 in the book before End");
  });

  test("below the last line is the end of the book", () {
    expect(landing(9, 3), "line 6 at 0 in the book at the end");
  });

  test("while a filter hides lines only folders take something in", () {
    expect(landing(1.1, 0, filtered: true), "into Act");
    expect(landing(2.5, 1, filtered: true), "nowhere");
    expect(landing(9, 0, filtered: true), "nowhere");
  });
}
