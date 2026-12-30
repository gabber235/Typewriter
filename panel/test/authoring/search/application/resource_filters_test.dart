import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("the search bar finds", () {
    for (final (query, found) in [
      (
        "NOT type:page",
        {"Quest", "Side quest", "Draft", "Main", "Side", "New"},
      ),
      ("book:Main OR book:New", {"Main", "Intro", "New"}),
      ("tag:quest", {"Side quest", "Main", "Side"}),
      ('tag:"Side quest"', {"Side"}),
      ("type:book NOT tag:Draft", {"Side", "New"}),
      ("tag:Quest tag:Draft", {"Main"}),
      ("(tag:Draft OR book:New) type:book", {"Main", "New"}),
      ("tag:Missing", <String>{}),
      ("type:book NOT tag:Missing", {"Main", "Side", "New"}),
      ("book:Main type:book", {"Main"}),
    ]) {
      test(query, () => expect(_found(_library, query), found));
    }
  });

  test("what already exists can be opened and not created", () {
    for (final (query, found) in [
      ("type:book action:Open", {"Main", "Side", "New"}),
      ("type:book NOT action:Create", {"Main", "Side", "New"}),
      ("action:Create OR tag:Draft", {"Main"}),
      ("type:book action:Create", <String>{}),
    ]) {
      expect(_found(_library, query), found, reason: query);
    }
  });

  test("a chain of filters stays one level deep, however long it is", () {
    final filter = _library.resourceFilter(
      _expression(_library, List.filled(40, "tag:Quest").join(" AND ")),
    );
    expect(
      (filter as skir.ResourceFilter_allWrapper).value.map((it) => it.kind),
      List.filled(40, skir.ResourceFilter_kind.linksWrapper),
    );
  });

  test("a word that several resources have means any of them", () {
    final [one, two] = [
      for (final id in ["book:1", "book:2"])
        Book(
          bookId: skir.ResourceId(value: id),
          title: "Intro",
          icon: "mdi:book",
          color: Colors.blue,
        ),
    ];
    final document = realmDocument(books: [one, two, book("Other")]);
    expect(
      document.resourcesMatching(
        document.resourceFilter(_expression(document, "book:Intro")),
      ),
      {one.bookId, two.bookId},
    );
  });

  group("a link makes a filter", () {
    test("by what marks a resource, and not by the elements it leads to", () {
      expect(
        ExampleRealm.shipped.catalog.resourceFilterSelectors.map(
          (it) => it.key,
        ),
        ["book:", "page:", "tag:", "saved:", "type:"],
      );
      expect(ExampleRealm.conformance.catalog.linkWords.keys, ["tag"]);
    });

    test("when an extension keeps what it leads to in a section of the Realm, "
        "one for all the links to it", () {
      final words = _quests.catalog.linkWords;
      expect(words.keys, unorderedEquals(["tag", "npc"]));
      expect(words["npc"]!.ends.keys, {_giver, _receiver});
      expect(words["npc"]!.selector.label, "Npc");
      expect(_found(_quests, "npc:Smith"), {"Forge", "Deliver"});
    });

    test("not when that is part of something, or anything at all", () {
      for (final document in [
        _withQuests(target: _npcType, npcsIn: libraryType("page")),
        _withQuests(target: libraryType("book")),
        _withQuests(target: null),
      ]) {
        expect(document.catalog.linkWords.keys, ["tag"]);
      }
    });
  });

  test("a relation that never loops counts only when it says which end is "
      "above", () {
    final tag = _library.resource(_quest.tagId)!.configuration;
    skir.ResourceLinkFilter link(AuthoringDocument document) =>
        (document.resourceFilter(
          _expression(document, "tag:Quest"),
        ) as skir.ResourceFilter_linksWrapper).value;
    expect(link(_library).through, hasLength(1));

    final parents = _library.catalog
        .endpointBindings(tag)
        .firstWhere(
          (it) => it.template.endpoint == link(_library).through.single,
        )
        .template;
    final opposite = _library.catalog.snapshot.relations
        .singleWhere((it) => it.first.id == parents.endpoint)
        .second
        .id;
    final bothEnds = _library.withCatalogEntries(
      endpointBindings: [(parents.toMutable()..endpoint = opposite).toFrozen()],
    );
    expect(link(bothEnds).through, isEmpty);
  });

  test("the values of a filter find something with the others", () {
    final document = _withElements(_library);
    Iterable<String> values(String filter, [String? others]) => document
        .resourceFilterValues(
          filter,
          others == null
              ? null
              : document.resourceFilter(_expression(document, others)),
        )
        .map((value) => value.text);

    expect(values("tag"), unorderedEquals(["Quest", "Side quest", "Draft"]));
    expect(
      values("tag", "book:Side"),
      unorderedEquals(["Quest", "Side quest"]),
    );
    expect(values("tag", "book:New"), isEmpty);
    expect(values("page", "book:Main"), ["Intro"]);
    expect(values("page", "book:New"), isEmpty);
    expect(values("book", "page:Intro"), ["Main"]);
    expect(values("book", "tag:Draft"), ["Main"]);
    expect(values("type", "book:New"), ["book"]);
    expect(values("type", "NOT type:book"), isNot(contains("book")));
  });

  test("a query names a place only by its own name, and by nothing it is "
      "outside of", () {
    final intro = page("Intro", book: _main);
    final other = book("Other");
    final document = _withElements(
      realmDocument(
        books: [_main, other],
        pages: [
          intro,
          page("End", book: other),
        ],
      ),
    );
    for (final (query, named) in [
      ("page:Intro", true),
      ("book:Main page:Intro", true),
      ("page:Intro type:element", true),
      ("book:Main", false),
      ("book:Other page:Intro", false),
      ("page:End", false),
      ("type:page", false),
    ]) {
      expect(
        document.isNamedPlace(
          intro.pageId,
          SearchQueryReading.parse(
            query,
            definitions: document.catalog.resourceFilterSelectors,
          ).context,
        ),
        named,
        reason: query,
      );
    }
  });
}

/// [document] in a catalog with a type whose resources stand in pages, so that
/// a filter can name a page.
AuthoringDocument _withElements(AuthoringDocument document) {
  final element = testTypeId("Element");
  return document.withCatalogEntries(
    types: [
      declaredRecord(
        element,
        searchKey: "element",
        display: defaultTypeDisplay("element"),
      ),
    ],
    relations: [
      testOwnershipRelation(
        "test.page.elements",
        owner: libraryType("page"),
        member: element,
      ),
    ],
  );
}

SearchSelectorExpression _expression(
  AuthoringDocument document,
  String query,
) => SearchQueryReading.parse(
  query,
  definitions: [
    ...document.catalog.resourceFilterSelectors,
    searchActionSelector,
  ],
).context.selectorExpression!;

/// The names of what [query] finds, without the root and its sections.
Set<String> _found(AuthoringDocument document, String query) => {
  for (final id in document.resourcesMatching(
    document.resourceFilter(_expression(document, query)),
  ))
    if (document.resource(id)! case final record
        when !document.catalog.isRealmRoot(record.configuration) &&
            !document.catalog.isRealmSection(record.configuration))
      document.catalog.appearanceOf(record).label,
};

final _quest = tag("Quest");
final _sideQuest = tag("Side quest", parents: [_quest.tagId]);
final _draft = tag("Draft");
final _main = book("Main", tags: [_quest.tagId, _draft.tagId]);

final _library = realmDocument(
  tags: [_quest, _sideQuest, _draft],
  books: [
    _main,
    book("Side", tags: [_sideQuest.tagId]),
    book("New"),
  ],
  pages: [page("Intro", book: _main)],
);

final _questType = testTypeId("Quest");
final _npcType = testTypeId("Npc");
final _giver = skir.EndpointId(value: "test.quest.giver:first");
final _receiver = skir.EndpointId(value: "test.quest.receiver:first");
final _quests = _withQuests(target: _npcType);

/// Quests an extension declares, whose giver and receiver both link to a
/// [target], or to anything without one. Smith gives Forge and receives
/// Deliver.
AuthoringDocument _withQuests({
  required skir.TypeDefinitionId? target,
  skir.TypeDefinitionId? npcsIn,
}) {
  final empty = realmDocument(tags: [_quest]);
  final byName = empty.catalog.snapshot.resourceDisplays.firstWhere(
    (display) =>
        display.target == skir.ResourceMatch.wrapDefinition(libraryType("tag")),
  );
  final document = empty.withCatalogEntries(
    types: [
      for (final (type, name) in [(_questType, "quest"), (_npcType, "npc")])
        declaredRecord(
          type,
          searchKey: name,
          display: defaultTypeDisplay(name),
          fields: {"name": skir.TypeTemplate.wrapScalar(skir.ScalarKind.text)},
        ),
    ],
    relations: [
      for (final (id, owner, member) in [
        ("test.library.quests", libraryType("library"), _questType),
        ("test.library.npcs", npcsIn ?? libraryType("library"), _npcType),
      ])
        testOwnershipRelation(id, owner: owner, member: member),
      for (final id in ["test.quest.giver", "test.quest.receiver"])
        _linkRelation(id, _questType, target ?? _npcType),
    ],
    endpointBindings: [
      for (final (field, end) in [("giver", _giver), ("receiver", _receiver)])
        skir.EndpointBindingTemplate(
          endpoint: end,
          containingResource: skir.NamedTypeTemplate(
            definition: _questType,
            arguments: const [],
          ),
          valueOwner: _questType,
          relativePath: skir.RelativeFieldPattern(
            segments: [skir.FieldPatternSegment.createField(name: field)],
          ),
          target: target == null
              ? skir.ResourceMatchTemplate.anyResource
              : skir.ResourceMatchTemplate.wrapDefinition(target),
          containsCollection: false,
        ),
    ],
    displays: [
      for (final type in [_questType, _npcType])
        (byName.toMutable()..target = skir.ResourceMatch.wrapDefinition(type))
            .toFrozen(),
    ],
  );
  skir.ResourceId id(String name) => skir.ResourceId(value: name);
  return document.copyWith(
    entries: {
      ...document.entries,
      for (final (type, name) in [
        (_questType, "Forge"),
        (_questType, "Deliver"),
        (_npcType, "Smith"),
        (_npcType, "Baker"),
      ])
        id(name): skir.AuthoringResource(
          id: id(name),
          content: skir.AuthoringRecord(
            configuration: document.catalog.beginSelection(type),
            types: const [],
            fields: [
              skir.FieldValue(
                name: "name",
                value: skir.DataValue.wrapStringValue(name),
              ),
            ],
          ),
        ),
    },
    links: [
      ...document.links,
      for (final (relation, quest, npc) in [
        ("test.quest.giver", "Forge", "Smith"),
        ("test.quest.receiver", "Forge", "Baker"),
        ("test.quest.giver", "Deliver", "Baker"),
        ("test.quest.receiver", "Deliver", "Smith"),
      ])
        skir.LinkProjection(
          contract: skir.RelationId(value: relation),
          first: id(quest),
          second: id(npc),
          firstLocation: null,
          secondLocation: null,
          inlet: null,
        ),
    ],
  );
}

skir.RelationContract _linkRelation(
  String id,
  skir.TypeDefinitionId holder,
  skir.TypeDefinitionId target,
) {
  skir.EndpointDefinition end(
    String name,
    skir.EndpointSlot slot,
    skir.TypeDefinitionId type,
  ) => skir.EndpointDefinition(
    id: skir.EndpointId(value: "$id:$name"),
    slot: slot,
    resource: skir.ResourceMatchTemplate.wrapDefinition(type),
    cardinality: skir.EndpointCardinality.many,
    onDelete: skir.RelationDeletePolicy.clear,
  );
  return skir.RelationContract(
    id: skir.RelationId(value: id),
    first: end("first", skir.EndpointSlot.first, holder),
    second: end("second", skir.EndpointSlot.second, target),
    families: const [],
  );
}
