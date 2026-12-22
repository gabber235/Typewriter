import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test(
    "a restricted collection offers the rows its source row matches",
    () async {
      final offered = await _search(
        TagGraph(),
        where: portableCall("value.equals", [
          inputExpression(TagGraph.rowBinding, field: "name"),
          textLiteral("Beta"),
        ]),
      );

      expect(offered.map((result) => result.title), ["Beta"]);
    },
  );

  test("a restriction can read the resource behind a row", () async {
    final offered = await _search(
      TagGraph(),
      where: portableCall("value.equals", [
        inputExpression(TagGraph.resourceBinding),
        skir.ExpressionNode.wrapLiteral(
          skir.ResourceId(value: "tag:one").toExpressionValue(),
        ),
      ]),
    );

    expect(offered.map((result) => result.title), ["Alpha"]);
  });

  test(
    "rows that read the same stay apart and choosing one writes its key",
    () async {
      final offered = await _search(TagGraph(duplicateKey: true));

      expect(offered.map((result) => result.title), ["Alpha", "Alpha"]);
      expect(offered.map((result) => result.id).toSet(), hasLength(2));
      expect(
        offered.map(
          (result) => (result.payload as PortableSearchPayload).selectedValue,
        ),
        [
          for (final tag in ["tag:one", "tag:two"])
            skir.ResourceId(value: tag).toExpressionValue(),
        ],
      );
    },
  );
}

/// The results a picker over the collection `tags` offers before anything is
/// typed: each shows the name of its tag and writes the key of its row.
Future<List<SearchResult>> _search(
  TagGraph tags, {
  skir.ExpressionNode? where,
}) async {
  final name = inputExpression(SearchControlScenario.rowBinding, field: "name");
  final fixture = SearchControlScenario(
    provider: skir.SearchProvider.createCollection(
      sourceId: "tags",
      result: skir.SearchResultMapping(
        rowBinding: declareBinding(
          SearchControlScenario.rowBinding,
          TagGraph.rowTemplate,
        ),
        keyBinding: declareBinding(
          SearchControlScenario.keyBinding,
          skir.TypeUse.wrapNamed(skir.resourceIdType).portableTemplate,
        ),
        selectedValue: inputExpression(SearchControlScenario.keyBinding),
        presentation: skir.PresentationNode.defaultInstance,
        label: name,
      ),
      where: where,
      selectors: const [],
    ),
  );
  final binding = fixture.bind(tags: tags);
  addTearDown(binding.dispose);
  addTearDown(binding.source.dispose);
  final ready = binding.source.snapshots.first;
  binding.source.initialize(SearchQueryContext.empty);
  return [
    for (final node in (await ready).nodes)
      if (node case SearchResultNode(:final result)) result,
  ];
}
