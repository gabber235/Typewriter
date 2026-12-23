import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_testkit/testing.dart";

void main() {
  final cherry = tag("Cherry");
  final apple = tag("Apple");
  final banana = tag("Banana");

  for (final (name, among, search, found, total) in [
    ("no names leave nothing out", null, "", ["Apple", "Banana"], null),
    ("an empty list finds nothing", <Tag>[], "", <String>[], 0),
    ("names keep the order", [cherry, apple], "", ["Apple", "Cherry"], 2),
    (
      "the total counts past the range",
      [cherry, banana, apple],
      "",
      ["Apple", "Banana"],
      3,
    ),
    ("a search still applies", [cherry, apple], "cherry", ["Cherry"], 1),
  ]) {
    test("a named read: $name", () {
      final double = testWorld([
        signedIn(ada, organization: acme),
        realm(tags: [cherry, apple, banana]),
      ]).requireRealm;

      final answer = double.readCollection(
        skir.ReadCollectionRequest(
          generation: double.document.generation,
          context: skir.OperationWorkingContext(
            confirmedObservation: double.document.confirmedObservation!,
            overlay: skir.OperationWorkingOverlay(
              upserts: const [],
              removals: const [],
            ),
          ),
          source: skir.CollectionReadSource.createResources(
            contexts: const [],
            roots: const [],
            target: null,
          ),
          search: search,
          range: skir.CollectionReadRange(from: 0, limit: 2),
          among: among?.map((tag) => tag.tagId),
        ),
      );

      final rows = (answer as skir.ReadCollectionResponse_rowsWrapper).value;
      expect(rows.rows.map((row) => row.key), [
        for (final name in found)
          skir.resourceIdValue(
            [
              cherry,
              apple,
              banana,
            ].singleWhere((tag) => tag.name == name).tagId,
          ),
      ]);
      expect(rows.total, total ?? double.document.entries.length);
    });
  }
}
