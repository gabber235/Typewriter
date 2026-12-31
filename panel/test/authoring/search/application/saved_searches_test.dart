import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final town = ExampleRealm.content.document;

  SearchSelectorExpression expression(String query) => SearchQueryReading.parse(
    query,
    definitions: town.catalog.resourceFilterSelectors,
  ).context.selectorExpression!;

  // Lists inside a filter are equal only when they are the same list.
  String written(skir.ResourceFilter filter) =>
      skir.ResourceFilter.serializer.toJsonCode(filter);

  Set<skir.ResourceId> found(AuthoringDocument document, String query) =>
      document.resourcesMatching(document.resourceFilter(expression(query)));

  for (final query in [
    "tag:World",
    "type:book NOT tag:Quest",
    'book:"The drowned lighthouse" OR type:tag',
    '(tag:Harbour OR tag:Quest) NOT book:"The drowned lighthouse"',
  ]) {
    test("$query finds the same once it is saved, and after that inside of "
        "another search", () {
      final (document, search) = town.saving({"Kept": expression(query)});
      expect(found(town, query), isNotEmpty);
      expect(
        written(document.savedSearch(search["Kept"]!)!.filter),
        written(town.resourceFilter(expression(query))),
      );
      expect(found(document, "saved:Kept"), found(town, query));
      expect(
        found(document, "saved:kept type:tag"),
        found(town, query).intersection(found(town, "type:tag")),
      );
    });
  }

  test("a search inside of another finds what both do, and one that is inside "
      "of itself finds nothing", () {
    final (document, search) = town.saving(
      {
        "Books": expression("type:book"),
        "Quests": expression("tag:Quest"),
        "Loop": expression("tag:Quest"),
      },
      narrows: {"Quests": "Books", "Loop": "Loop"},
    );
    expect(search, hasLength(3));
    expect(found(document, "saved:Quests"), found(town, "type:book tag:Quest"));
    expect(found(document, "saved:Loop"), isEmpty);
    expect(
      document
          .resourceFilterValues(
            savedSearchSelector.id,
            document.resourceFilter(expression("type:book")),
          )
          .map((value) => value.text),
      unorderedEquals(["Books", "Quests", "Harbour stories"]),
    );
  });

  test("a saved search adds only the word saved", () {
    final words = town.catalog.resourceFilterSelectors.map((it) => it.key);
    expect(words, contains("saved:"));
    expect(words, isNot(anyOf(contains("target:"), contains("narrows:"))));
  });

  testWidgets("the main search saves its filters under the words beside them", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]);
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.queryBar.type("tag:Harbour NOT tag:World Port towns");
    await panel.settle();
    await panel.search.result("Save this search").tap();
    await panel.settle();

    final document = panel.workingDocument;
    final [id] = [
      for (final id in document.entries.keys)
        if (document.isSavedSearch(id) && !town.entries.containsKey(id)) id,
    ];
    expect(
      document.catalog.appearanceOf(document.resource(id)!).label,
      "Port towns",
    );
    expect(
      written(document.savedSearch(id)!.filter),
      written(town.resourceFilter(expression("tag:Harbour NOT tag:World"))),
    );
  });
}

extension on AuthoringDocument {
  /// This document with a saved search for each of [searches], by name.
  (AuthoringDocument, Map<String, skir.ResourceId>) saving(
    Map<String, SearchSelectorExpression> searches, {
    Map<String, String> narrows = const {},
  }) {
    final ids = {
      for (final name in searches.keys)
        name: skir.ResourceId(value: "search:$name"),
    };
    skir.FieldValue field(String name, skir.DataValue value) =>
        skir.FieldValue(name: name, value: value);
    final added = {
      for (final MapEntry(key: name, value: expression) in searches.entries)
        ids[name]!: skir.AuthoringResource(
          id: ids[name]!,
          content: skir.AuthoringRecord(
            types: const [],
            configuration: catalog.beginSelection(savedSearchTypeId),
            fields: [
              field("name", skir.DataValue.wrapStringValue(name)),
              field(
                "filter",
                catalog.storedFilter(resourceFilter(expression))!,
              ),
              if (narrows[name] case final outer?)
                field(
                  "narrows",
                  skir.DataValue.createLink(
                    endpoint: skir.EndpointId(value: "narrows"),
                    target: skir.LinkTarget(
                      resource: ids[outer]!,
                      opposite: null,
                      inlet: null,
                    ),
                  ),
                ),
            ],
          ),
        ),
    };
    return (
      AuthoringDocument(
        catalog: catalog,
        entries: {...entries, ...added},
        links: links,
      ),
      ids,
    );
  }
}
