import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("the Realm finds rows past the first range, and later ranges are read "
      "when a list comes near", () async {
    final picker = _Picker(
      TagGraph(
        graph: {
          "tag:one": [],
          for (var index = 101; index < 250; index++) "tag:$index": [],
        },
      ),
    );
    await picker.search("");
    expect(picker.titles, hasLength(100));
    expect(picker.last.nodes.whereType<SearchGapNode>().single.count, 50);

    picker.source.demandRange(
      SearchDemand(visible: {picker.results[90].id, picker.results[99].id}),
    );
    await pumpEventQueue();
    expect(picker.titles, hasLength(150));

    // The best match lies past the first range and comes first. No name holds
    // the text, as when the Realm matched it in nested content.
    picker.tags.realm.answerReadCollection = (request) async =>
        skir.ReadCollectionResponse.createRows(
          rows: [
            for (final id in ["tag:249", "tag:120"])
              skir.CollectionReadRow(
                key: skir.resourceIdValue(skir.ResourceId(value: id)),
                resource: skir.ResourceId(value: id),
              ),
          ],
          total: 2,
        );
    await picker.search("best");
    expect(picker.titles, ["tag:249", "tag:120"]);
    expect(picker.tags.realm.collectionReads.last.search, "best");
  });

  test("a restriction goes to the Realm with what it reads: values for the "
      "query and selectors, locations for authored inputs", () async {
    final colour = skir.ExpressionBindingId(value: "colour");
    final where = portableCall("logic.all", [
      for (final id in [
        TagGraph.rowBinding,
        TagGraph.resourceBinding,
        TagGraph.nextBinding,
        TagGraph.lookupBinding,
        SearchControlScenario.queryBinding,
        colour,
        colour,
      ])
        inputExpression(id),
    ]);
    final picker = _Picker(
      TagGraph(),
      where: where,
      selectors: [
        skir.SearchSelectorDefinition(
          selectorId: "colour",
          key: "colour",
          valueBinding: declareBinding(colour, textTemplate),
          values: skir.SearchSelectorValues.freeText,
          caseSensitive: false,
          multiplicity: skir.SearchSelectorMultiplicity.single,
          color: null,
        ),
      ],
    );
    await picker.search(
      "al",
      selectors: [
        const SearchParsedSelector(
          selectorId: "colour",
          key: "colour",
          value: "red",
        ),
      ],
    );

    skir.CollectionFilterInput value(
      skir.ExpressionBindingId id,
      skir.DataValue value,
    ) => skir.CollectionFilterInput(
      binding: id,
      value: skir.CollectionFilterValue.wrapValue(value),
    );
    expect(
      picker.tags.realm.collectionReads.last.source,
      skir.CollectionReadSource.createProjected(
        collection: picker.tags.material.collectionNamed("tags"),
        filter: skir.CollectionFilter(
          where: where,
          inputs: [
            skir.CollectionFilterInput(
              binding: TagGraph.nextBinding,
              value: skir.CollectionFilterValue.wrapLocation(
                authoredFieldLocation(_one, ["next"]),
              ),
            ),
            value(TagGraph.lookupBinding, _one.toExpressionValue()),
            value(
              SearchControlScenario.queryBinding,
              skir.DataValue.wrapStringValue("al"),
            ),
            value(colour, skir.DataValue.wrapStringValue("red")),
          ],
        ),
      ),
    );
  });

  test(
    "rows that read the same stay apart and choosing one writes its key",
    () async {
      final picker = _Picker(TagGraph(duplicateKey: true));
      await picker.search("");

      expect(picker.titles, ["Alpha", "Alpha"]);
      expect(picker.results.map((result) => result.id).toSet(), hasLength(2));
      expect(picker.chosen, [
        _one.toExpressionValue(),
        _two.toExpressionValue(),
      ]);
    },
  );

  test("a row keyed by another value shows its resource and writes its "
      "key", () async {
    final picker = _Picker(TagGraph(projected: true));
    picker.tags.realm.answerReadCollection = (_) async =>
        skir.ReadCollectionResponse.createRows(
          rows: [
            skir.CollectionReadRow(
              key: skir.DataValue.wrapStringValue("Beta"),
              resource: _two,
            ),
          ],
          total: 1,
        );
    await picker.search("");

    expect(picker.titles, ["Beta"]);
    expect(picker.chosen, [skir.DataValue.wrapStringValue("Beta")]);
  });

  test("an unsaved edit goes along and shows in the rows", () async {
    final picker = _Picker(TagGraph());
    await picker.search("");
    expect(picker.titles, ["Alpha", "Beta"]);

    picker.rename(_two, "Aardvark");
    await pumpEventQueue();

    expect(picker.titles, contains("Aardvark"));
    expect(
      picker
          .tags
          .realm
          .collectionReads
          .last
          .context
          .overlay
          .upserts
          .single
          .resource,
      _two,
    );
  });

  test("losing access takes every row back", () async {
    final picker = _Picker(TagGraph());
    await picker.search("");
    expect(picker.titles, isNotEmpty);

    picker.tags.realm.answerReadCollection = (_) async =>
        throw ApiException.notAuthenticated();
    await picker.search("a");

    expect(picker.last.status, SearchSourceStatus.error);
    expect(picker.last.nodes, isEmpty);
  });

  test("a row an edit took out of the restriction cannot be chosen while its "
      "refresh is still running", () async {
    final picker = _Picker(TagGraph(), where: _anyRow);
    await picker.search("");
    final beta = picker.results.last;

    final refresh = Completer<skir.ReadCollectionResponse>();
    picker.tags.realm.answerReadCollection = (request) async =>
        request.among == null ? refresh.future : _noRows;
    picker.rename(_two, "Aardvark");
    await pumpEventQueue();
    expect(picker.last.status, SearchSourceStatus.loading);
    expect(picker.titles, contains("Aardvark"));

    expect(
      await picker.binding.choose(beta),
      isA<PortableSearchSelectionRejected>(),
    );
    expect(picker.binding.feedback.value, "This can no longer be chosen here");
    expect(picker.host.written, isNull);
    final asked = picker.tags.realm.collectionReads.last;
    expect(asked.among, [_two]);
    expect(asked.search, isEmpty);
    expect(asked.source, picker.tags.realm.collectionReads.first.source);
    expect(asked.context.overlay.upserts.single.resource, _two);
  });

  test("closing while a choice is confirmed writes nothing", () async {
    final picker = _Picker(TagGraph());
    await picker.search("");
    final answer = Completer<skir.ReadCollectionResponse>();
    final reads = picker.tags.realm.collectionReads.length;
    picker.tags.realm.answerReadCollection = (_) => answer.future;
    final choosing = picker.binding.choose(picker.results.last);
    await pumpEventQueue();
    expect(picker.tags.realm.collectionReads, hasLength(reads + 1));

    picker.binding.dispose();
    answer.complete(
      skir.ReadCollectionResponse.createRows(
        rows: [
          skir.CollectionReadRow(
            key: skir.resourceIdValue(_two),
            resource: _two,
          ),
        ],
        total: 1,
      ),
    );
    expect(await choosing, isA<PortableSearchSelectionRejected>());
    expect(picker.host.written, isNull);
  });

  test("a remembered choice is confirmed again, also after an edit", () async {
    final picker = _Picker(TagGraph(), where: _anyRow, remembers: true);
    await picker.search("");
    expect(
      await picker.binding.choose(picker.results.last),
      const PortableSearchSelectionResult.applied(added: true),
    );
    await pumpEventQueue();
    final remembered = picker.remembered.single;
    await picker.binding.choose(picker.results.first);
    expect(picker.host.written, _one.toExpressionValue());

    // Another name is still the same tag.
    picker.rename(_two, "Gamma");
    await pumpEventQueue();
    expect(
      await picker.binding.choose(remembered),
      const PortableSearchSelectionResult.applied(added: true),
    );
    await picker.binding.choose(picker.results.first);

    picker.tags.realm.answerReadCollection = (_) async => _noRows;
    expect(
      await picker.binding.choose(remembered),
      isA<PortableSearchSelectionRejected>(),
    );
    expect(picker.host.written, _one.toExpressionValue());
  });

  test("a choice whose key or value changed is refused, as is one the Realm "
      "cannot confirm", () async {
    final picker = _Picker(TagGraph(projected: true));
    await picker.search("");
    final beta = picker.results.last;
    expect(picker.chosen.last, skir.DataValue.wrapStringValue("Beta"));

    picker.tags.realm.answerReadCollection = (_) async =>
        throw StateError("The link dropped");
    await picker.binding.choose(beta);
    expect(picker.binding.feedback.value, contains("The link dropped"));

    picker.tags.realm.answerReadCollection = null;
    picker.rename(_two, "Gamma");
    await pumpEventQueue();
    await picker.binding.choose(beta);
    expect(picker.binding.feedback.value, "This can no longer be chosen here");
    expect(picker.host.written, isNull);

    final byKey = _Picker(
      TagGraph(),
      selectedValue: inputExpression(
        SearchControlScenario.rowBinding,
        field: "name",
      ),
    );
    await byKey.search("");
    final before = byKey.results.last;
    byKey.rename(_two, "Gamma");
    await pumpEventQueue();
    await byKey.binding.choose(before);
    expect(byKey.binding.feedback.value, contains("changed"));
    expect(byKey.host.written, isNull);
  });

  test("a chosen value the collection no longer offers can still be "
      "removed", () async {
    final picker = _Picker(TagGraph(), multiple: true);
    await picker.search("");
    final beta = picker.results.last;
    expect(
      await picker.binding.choose(beta),
      const PortableSearchSelectionResult.applied(added: true),
    );

    picker.tags.realm.answerReadCollection = (_) async => _noRows;
    expect(
      await picker.binding.choose(beta),
      const PortableSearchSelectionResult.applied(added: false),
    );
    expect(
      await picker.binding.choose(beta),
      isA<PortableSearchSelectionRejected>(),
    );
  });
}

/// A restriction that reads the row and keeps all of them.
final _anyRow = portableCall("value.equals", [
  inputExpression(TagGraph.rowBinding, field: "name"),
  inputExpression(TagGraph.rowBinding, field: "name"),
]);

final _noRows = skir.ReadCollectionResponse.createRows(
  rows: const [],
  total: 0,
);

final _one = skir.ResourceId(value: "tag:one");
final _two = skir.ResourceId(value: "tag:two");

/// The search of a picker over the collection `tags`: each result shows the
/// name of its tag and writes [selectedValue], or else the key of its row.
/// It [remembers] choices when asked.
final class _Picker {
  _Picker(
    this.tags, {
    skir.ExpressionNode? where,
    List<skir.SearchSelectorDefinition> selectors = const [],
    skir.ExpressionNode? selectedValue,
    bool multiple = false,
    bool remembers = false,
  }) {
    final collection = skir.SearchProvider.createCollection(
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
        selectedValue:
            selectedValue ?? inputExpression(SearchControlScenario.keyBinding),
        presentation: skir.PresentationNode.defaultInstance,
        label: inputExpression(SearchControlScenario.rowBinding, field: "name"),
      ),
      where: where,
      selectors: selectors,
    );
    final scenario = SearchControlScenario(
      catalog: tags.scope.catalog,
      multiple: multiple,
      provider: remembers
          ? skir.SearchProvider.createHistory(
              historyKey: "recent",
              label: textLiteral("Recent"),
              capacity: 5,
              child: collection,
            )
          : collection,
    );
    host = scenario.host;
    binding = scenario.bind(tags: tags);
    source = binding.source;
    addTearDown(binding.dispose);
    addTearDown(source.dispose);
    source.snapshots.listen((snapshot) => last = snapshot);
  }

  final TagGraph tags;
  late final FakeSearchHost host;
  late final PortableSearchBinding binding;
  late final SearchSource source;
  late SearchSourceSnapshot last;
  var _opened = false;

  List<SearchResult> get results => [
    for (final node in last.nodes)
      if (node case SearchResultNode(:final result)) result,
  ];

  List<SearchResult> get remembered => [
    for (final node in last.nodes)
      if (node case SearchSectionNode(:final children))
        for (final child in children)
          if (child case SearchResultNode(:final result)) result,
  ];

  void rename(skir.ResourceId tag, String name) => tags.editing
      .edit(
        label: "Rename",
        policy: EditorCommitPolicy.applyResource,
        apply: (edit) => edit.set(
          authoredFieldLocation(tag, ["name"]),
          skir.DataValue.wrapStringValue(name),
        ),
      )
      .requireAccepted();

  List<String?> get titles => [for (final result in results) result.title];

  /// What choosing each result writes.
  List<skir.DataValue> get chosen => [
    for (final result in results)
      (result.payload as PortableSearchPayload).selectedValue,
  ];

  /// Searches for [text] and waits for the Realm.
  Future<void> search(
    String text, {
    List<SearchParsedSelector> selectors = const [],
  }) async {
    final query = SearchQueryContext(
      normalizedQuery: text,
      selectors: selectors,
    );
    _opened ? source.search(query) : source.initialize(query);
    _opened = true;
    await pumpEventQueue();
  }
}
