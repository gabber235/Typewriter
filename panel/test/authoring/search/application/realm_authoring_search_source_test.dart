import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final dragon = tag("Dragon");
  final goblin = tag("Goblin");

  test("each query reads the Realm once, with one capture of the unsaved "
      "edits", () async {
    final search = await _search([dragon]);
    search.controller.updateQuery("dragon");
    await pumpEventQueue();

    expect(search.titles, ["Dragon"]);
    expect(search.reads.map((read) => read.search), ["", "dragon"]);
    expect(
      search.reads.first.context,
      same(search.reads.last.context),
      reason: "nothing changed between the queries",
    );
  });

  test("a search opened before the saved document arrived answers once it "
      "has", () async {
    final world = testWorld([
      signedIn(ada, organization: acme),
      realm(tags: [dragon]),
    ]);
    final controller = world.realmSearch();
    expect(controller.snapshot.status, SearchSourceStatus.loading);

    await world.openRealmEditing();
    await pumpEventQueue();

    expect(controller.snapshot.status, SearchSourceStatus.ready);
    expect(_Search(world, controller).titles, contains("Dragon"));
  });

  group("a type filter", () {
    final story = book("Story");
    Future<_Search> open(String query) async {
      final world = testWorld([
        signedIn(ada, organization: acme),
        realm(
          tags: [dragon],
          books: [story],
          pages: [page("Intro", book: story)],
        ),
      ]);
      await world.openRealmEditing();
      final controller = world.realmSearch(query: query);
      await pumpEventQueue();
      return _Search(world, controller);
    }

    test("finds only resources of that type", () async {
      final search = await open("type:book");
      expect(search.titles, ["Story"]);

      search.controller.updateQuery("type:Book missing");
      await pumpEventQueue();
      expect(search.titles, isEmpty);
    });

    test("finds nothing for a type that does not exist", () async {
      final search = await open("type:Missing");
      expect(search.titles, isEmpty);
      expect(search.controller.snapshot.status, SearchSourceStatus.ready);
    });

    test("offers the types the Realm has resources of", () async {
      final search = await open("");
      final types = await search.controller.completeSelector(
        const SearchSelectorCompletionRequest(selectorId: "type", partial: ""),
      );
      expect(
        types.values.map((value) => value.text),
        containsAll(["tag", "book", "page"]),
      );
      final some = await search.controller.completeSelector(
        const SearchSelectorCompletionRequest(
          selectorId: "type",
          partial: "boo",
        ),
      );
      expect(some.values.map((value) => value.text), ["book"]);
    });

    test("goes with the owner a resource is in", () async {
      final search = await open("book:Story");
      expect(search.titles, ["Intro", "Story"]);

      search.controller.updateQuery("book:Story type:page");
      await pumpEventQueue();
      expect(search.titles, ["Intro"]);
    });

    test("and an owner that does not exist find nothing", () async {
      final search = await open("book:Missing");
      expect(search.titles, isEmpty);
      expect(search.controller.snapshot.status, SearchSourceStatus.ready);
    });

    test("with or and not reaches the Realm as it was written", () async {
      final search = await open("NOT type:page");
      expect(search.titles, containsAll(["Dragon", "Story"]));
      expect(search.titles, isNot(contains("Intro")));
      expect(
        search.reads.last.filter,
        skir.ResourceFilter.createNot(
          filter: skir.ResourceFilter.wrapType(libraryType("page")),
        ),
      );

      search.controller.updateQuery("type:tag OR type:page");
      await pumpEventQueue();
      expect(search.titles, ["Dragon", "Intro"]);
    });
  });

  group("in a place", () {
    final main = book("Main", tags: [dragon.tagId]);
    final other = book("Other", tags: [dragon.tagId]);
    Future<_Search> open(String query, {Set<String> types = const {"page"}}) =>
        _inPlace(
          query,
          SearchPlace(
            owner: main.bookId,
            types: {for (final type in types) libraryType(type)},
          ),
          realm(
            tags: [dragon, goblin],
            books: [main, other],
            pages: [
              page("Intro", book: main),
              page("Outside", book: other),
            ],
          ),
        );

    for (final (query, found) in [
      ("", ["Intro"]),
      ("outside", <String>[]),
      ("book:Other OR book:Main", ["Intro"]),
      ("book:Main OR type:page", ["Intro"]),
      ("NOT book:Main", <String>[]),
      ("NOT book:Other", ["Intro"]),
      ("NOT type:book", ["Intro"]),
      ("NOT (book:Main AND type:book)", ["Intro"]),
      ("book:Missing OR type:tag OR type:page", ["Intro"]),
    ]) {
      test('"$query" never reaches outside of it', () async {
        final search = await open(query, types: {"page", "tag"});
        expect(search.titles, found);
      });
    }

    test("a filter offers only what is found there", () async {
      final search = await open("", types: {"book"});
      Future<Iterable<String>> values(String filter, [String? others]) async =>
          (await search.controller.completeSelector(
            SearchSelectorCompletionRequest(
              selectorId: filter,
              partial: "",
              scope: others == null
                  ? null
                  : SearchQueryReading.parse(
                      others,
                      definitions: search.source.selectors,
                    ).context.selectorExpression,
            ),
          )).values.map((value) => value.text);
      expect(await values("type"), ["book"]);
      expect(await values("tag"), ["Dragon"]);
      expect(await values("tag", "NOT tag:Dragon"), isEmpty);
    });

    test("only the filters that tell its things apart are there", () async {
      Future<Iterable<String>> keys(Set<String> types) async =>
          (await open("", types: types)).source.selectors
              .whereType<KeyValueSelectorDefinition>()
              .map((filter) => filter.key);
      expect(await keys({"book"}), ["tag:"]);
      expect(await keys({"page"}), ["book:"]);
      expect(await keys({"book", "page"}), ["book:", "tag:", "type:"]);
    });
  });

  test("unsaved edits decide which resources are found", () async {
    final search = await _search([dragon, goblin], query: "dragon");
    search.realm.holdSaves = true;
    expect(search.titles, ["Dragon"]);

    search.rename(goblin, "Dragon Slayer");
    await pumpEventQueue();
    expect(search.titles, ["Dragon", "Dragon Slayer"]);

    final created = skir.ResourceId(value: "tag:new");
    search.edit(
      (edit) =>
          edit.create(created, search.realm.document.resource(dragon.tagId)!),
    );
    await pumpEventQueue();
    expect(search.titles, ["Dragon", "Dragon", "Dragon Slayer"]);

    search.edit((edit) => edit.delete(dragon.tagId));
    await pumpEventQueue();
    expect(search.ids, [created, goblin.tagId]);
    expect(
      search.realm.document.entry(dragon.tagId),
      isNotNull,
      reason: "the Realm still holds what is only deleted here",
    );
  });

  test("a resource deleted while a read is out never comes back with its "
      "answer", () async {
    final search = await _search([dragon, goblin]);
    search.realm.holdSaves = true;
    final answers = <void Function()>[];
    search.realm.answerReadCollection = (request) {
      final answer = search.realm.readCollection(request);
      final reply = Completer<skir.ReadCollectionResponse>();
      answers.add(() => reply.complete(answer));
      return reply.future;
    };
    search.controller.updateQuery("dragon");
    await pumpEventQueue();

    search.edit((edit) => edit.delete(dragon.tagId));
    await pumpEventQueue();
    answers.removeAt(0)();
    await pumpEventQueue();
    expect(search.titles, isEmpty);
    expect(search.controller.snapshot.status, SearchSourceStatus.loading);

    answers.removeAt(0)();
    await pumpEventQueue();
    expect(search.titles, isEmpty);
    expect(search.controller.snapshot.status, SearchSourceStatus.ready);
    expect(answers, isEmpty);
  });

  test("the answer to an earlier query is ignored", () async {
    final search = await _search([dragon, goblin]);
    final late = Completer<skir.ReadCollectionResponse>();
    search.realm.answerReadCollection = (request) async =>
        request.search == "dragon"
        ? late.future
        : search.realm.readCollection(request);
    search.controller.updateQuery("dragon");
    await pumpEventQueue();
    search.controller.updateQuery("goblin");
    await pumpEventQueue();

    late.complete(search.realm.readCollection(search.reads[1]));
    await pumpEventQueue();

    expect(search.titles, ["Goblin"]);
    expect(search.controller.snapshot.status, SearchSourceStatus.ready);
  });

  test("a read refused as stale refreshes the saved state and reads "
      "again", () async {
    final search = await _search([dragon]);
    final serve = search.realm.document;
    var refused = 0;
    search.realm
      ..answerRefresh = () async {
        return serve.copyWith(
          confirmedObservation: skir.AuthoringObservationId(value: "newer"),
        );
      }
      ..answerReadCollection = (request) async =>
          request.context.confirmedObservation.value == "newer"
          ? skir.ReadCollectionResponse.createRows(
              rows: [
                skir.CollectionReadRow(
                  key: skir.resourceIdValue(dragon.tagId),
                  resource: null,
                ),
              ],
              total: 1,
            )
          : _stale(() => refused++);

    search.controller.updateQuery("dragon");
    await pumpEventQueue();

    expect(refused, 1);
    expect(search.titles, ["Dragon"]);
    expect(search.controller.snapshot.status, SearchSourceStatus.ready);
  });

  test("a read that stays stale fails without rows instead of asking "
      "forever", () async {
    final search = await _search([dragon]);
    var refused = 0;
    search.realm.answerReadCollection = (_) async => _stale(() => refused++);

    search.controller.updateQuery("dragon");
    await pumpEventQueue();

    expect(refused, 2);
    expect(search.titles, isEmpty);
    expect(search.controller.snapshot.status, SearchSourceStatus.error);
  });

  test("the Realm is asked for a further range once the list comes near it, "
      "and an edit keeps what is shown", () async {
    final search = await _search(_monsters(230), query: "monster");
    search.realm.holdSaves = true;
    expect(search.titles, _numbered(0, 100));
    expect(search.gaps, [100]);
    expect(search.controller.snapshot.guidance.single.title, "230 resources");

    search.show(0, 60);
    await pumpEventQueue();
    expect(search.ranges, [0]);

    search.show(70, 80);
    expect(search.controller.snapshot.status, SearchSourceStatus.loading);
    expect(
      search.titles,
      _numbered(0, 100),
      reason: "found rows stay while the next range loads",
    );
    search.show(71, 81);
    await pumpEventQueue();
    search.show(71, 81);
    await pumpEventQueue();
    expect(search.titles, _numbered(0, 200));
    expect(search.gaps, [30]);
    expect(search.ranges, [0, 100], reason: "one range is read once");

    search.rename(search.tags.first, "Monster 999");
    await pumpEventQueue();
    expect(search.titles, ["Monster 999", ..._numbered(1, 200)]);
    expect(search.ranges.take(4), [0, 100, 0, 100]);
  });

  group("while a list shows the result", () {
    test("values change in place and a new order waits until it is asked "
        "for", () async {
      final search = await _search(_monsters(3), query: "monster");
      search.realm.holdSaves = true;
      search.show(0, 3);

      search.rename(search.tags.first, "Monster 999");
      await pumpEventQueue();
      expect(search.titles, ["Monster 999", "Monster 101", "Monster 102"]);
      expect(search.orderNotice, isNotNull);
      expect(search.controller.snapshot.status, SearchSourceStatus.ready);

      search.askNewOrder();
      expect(search.titles, ["Monster 101", "Monster 102", "Monster 999"]);
      expect(search.orderNotice, isNull);
    });

    test("a resource it had not loaded enters the result with the new "
        "order", () async {
      final search = await _search(_monsters(230), query: "monster");
      search.realm.holdSaves = true;
      search.show(0, 10);

      search.rename(search.tags[210], "Monster 100 B");
      await pumpEventQueue();
      expect(search.titles, _numbered(0, 100));
      expect(search.orderNotice, isNotNull);

      search.askNewOrder();
      expect(search.titles.take(3), [
        "Monster 100",
        "Monster 100 B",
        "Monster 101",
      ]);
    });

    test("a shown row that moves far away is asked about by its ID", () async {
      final search = await _search(_monsters(230), query: "monster");
      search.realm.holdSaves = true;
      search.show(0, 10);

      search.rename(search.tags.first, "Monster 999");
      await pumpEventQueue();

      final named = search.reads.where((read) => read.among != null).single;
      expect(named.among, [search.tags.first.tagId]);
      expect(named.source, search.reads.first.source);
      expect(search.titles.first, "Monster 999");
    });

    test("a change during a read counts, and the answer it made old does "
        "not", () async {
      final search = await _search(_monsters(3), query: "monster");
      search.realm.holdSaves = true;
      search.show(0, 3);
      final answer = search.holdNextRead();

      search.rename(search.tags.first, "Monster 999");
      await pumpEventQueue();
      search
        ..rename(search.tags.first, "Monster 100")
        ..rename(search.tags.last, "Monster 000");
      await pumpEventQueue();
      expect(search.titles, ["Monster 100", "Monster 101", "Monster 000"]);
      answer();
      await pumpEventQueue();
      expect(search.titles, ["Monster 100", "Monster 101", "Monster 000"]);

      search.askNewOrder();
      expect(search.titles, ["Monster 000", "Monster 100", "Monster 101"]);
    });

    test("an order asked for during a read is not held back by its "
        "answer", () async {
      final search = await _search(_monsters(3), query: "monster");
      search.realm.holdSaves = true;
      search
        ..show(0, 3)
        ..rename(search.tags.first, "Monster 999");
      await pumpEventQueue();

      final answer = search.holdNextRead();
      search.rename(search.tags[1], "Monster 101 B");
      await pumpEventQueue();
      search.askNewOrder();
      answer();
      await pumpEventQueue();

      expect(search.titles, ["Monster 101 B", "Monster 102", "Monster 999"]);
      expect(search.orderNotice, isNull);
    });

    test("a deleted or no longer found resource goes at once while an order "
        "waits", () async {
      final search = await _search(_monsters(4), query: "monster");
      search.realm.holdSaves = true;
      search
        ..show(0, 4)
        ..rename(search.tags.first, "Monster 999");
      await pumpEventQueue();

      final answer = search.holdNextRead();
      search.edit((edit) => edit.delete(search.tags[1].tagId));
      await pumpEventQueue();
      expect(search.titles, ["Monster 999", "Monster 102", "Monster 103"]);
      answer();
      await pumpEventQueue();

      search.rename(search.tags[2], "Goblin");
      await pumpEventQueue();
      expect(search.titles, ["Monster 999", "Monster 103"]);
      expect(search.orderNotice, isNotNull);
    });

    test("another query starts in its own order", () async {
      final search = await _search(_monsters(3), query: "monster");
      search.realm.holdSaves = true;
      search
        ..show(0, 3)
        ..rename(search.tags.first, "Monster 999");
      await pumpEventQueue();

      search.controller.updateQuery("mon");
      await pumpEventQueue();

      expect(search.titles, ["Monster 101", "Monster 102", "Monster 999"]);
      expect(search.orderNotice, isNull);
    });

    test("losing access clears the rows and the waiting order", () async {
      final search = await _search(_monsters(3), query: "monster");
      search.realm.holdSaves = true;
      search
        ..show(0, 3)
        ..rename(search.tags.first, "Monster 999");
      await pumpEventQueue();
      search.realm.answerReadCollection = (_) async =>
          throw const NatsClientException(
            kind: NatsFailureKind.permission,
            message: "The test took access away",
          );

      search.rename(search.tags.last, "Monster 000");
      await pumpEventQueue();

      expect(search.controller.snapshot.nodes, isEmpty);
      expect(search.orderNotice, isNull);
    });
  });

  test("unsaved edits of an older catalog are not searched as if it were still "
      "the current one", () async {
    final search = await _search([dragon], query: "dragon");
    search.realm.holdSaves = true;
    search.rename(dragon, "Dragon Lord");
    await pumpEventQueue();
    final asked = search.reads.length;

    search.realm.serve(
      search.realm.document.withCatalogGeneration("catalog:changed"),
    );
    await pumpEventQueue();
    final editing = search.editing!;
    expect(
      editing.workspace.confirmed.generation,
      isNot(editing.document.generation),
      reason: "the unsaved edits still stand on the older catalog",
    );
    search.controller.triggerQuery();
    await pumpEventQueue();

    expect(search.reads, hasLength(asked));
    expect(search.controller.snapshot.status, SearchSourceStatus.error);
  });

  test("ranges far from the list are dropped, except the first and those with "
      "a row the list keeps", () async {
    final search = await _search(_monsters(900), query: "monster");
    for (var first = 0; first < 880; first += 20) {
      search.show(first, first + 20, kept: {if (first > 260) 250});
      await pumpEventQueue();
    }
    expect(search.ranges, [for (var from = 0; from < 900; from += 100) from]);
    expect(search.titles, [
      ..._numbered(0, 400),
      ..._numbered(700, 900),
    ], reason: "the neighbours of a needed range stay as well");
    expect(search.gaps, [100, 100, 100]);

    search.showGap(5);
    await pumpEventQueue();
    expect(search.ranges.last, 500);
    expect(search.titles, containsAll(_numbered(500, 600)));
  });

  test("a failed further range keeps the found rows and is read again only "
      "after the list left it", () async {
    final search = await _search(_monsters(150), query: "monster");
    search.realm.answerReadCollection = (_) async =>
        throw StateError("The link dropped");

    search.show(80, 90);
    await pumpEventQueue();
    expect(search.titles, hasLength(100));
    expect(search.controller.snapshot.status, SearchSourceStatus.error);
    search
      ..show(80, 90)
      ..show(85, 95);
    await pumpEventQueue();
    expect(search.ranges, [0, 100]);

    search.realm.answerReadCollection = null;
    search.show(40, 50);
    await pumpEventQueue();
    expect(
      search.controller.snapshot.status,
      SearchSourceStatus.error,
      reason: "the range is still missing",
    );
    search.show(80, 90);
    await pumpEventQueue();
    expect(search.titles, hasLength(150));
    expect(search.controller.snapshot.status, SearchSourceStatus.ready);
  });

  for (final (by, refuse) in <(String, skir.ReadCollectionResponse Function())>[
    (
      "the connection",
      () => throw const NatsClientException(
        kind: NatsFailureKind.permission,
        message: "The test took access away",
      ),
    ),
    (
      "the Realm",
      () => skir.ReadCollectionResponse.createPermissionDeniedError(
        diagnostics: [
          skir.AuthoringDiagnostic(
            code: "permission_denied",
            message: "The test took access away",
            resource: null,
            path: null,
          ),
        ],
      ),
    ),
  ]) {
    test("access refused by $by while a further range is read clears the found "
        "rows until a search is allowed again", () async {
      final search = await _search(_monsters(150), query: "monster");
      search.realm.answerReadCollection = (_) async => refuse();

      search.show(80, 90);
      expect(search.titles, hasLength(100));
      await pumpEventQueue();
      expect(search.ranges, [0, 100]);
      expect(search.controller.snapshot.status, SearchSourceStatus.error);
      expect(search.controller.snapshot.nodes, isEmpty);

      search.realm.answerReadCollection = null;
      search.controller.triggerQuery();
      await pumpEventQueue();
      expect(search.titles, hasLength(100));
    });
  }

  test("what a list showed of an earlier query reads nothing", () async {
    final search = await _search(_monsters(230), query: "monster");
    search.controller.updateQuery("mon");
    search.show(80, 90);
    await pumpEventQueue();
    expect(search.ranges, [0, 0]);

    search.source.dispose();
    search.show(80, 90);
    await pumpEventQueue();
    expect(search.ranges, [0, 0]);
  });

  test("a result reads as its resource, not as the whole document", () async {
    final search = await _search([dragon], query: "dragon");

    final row =
        (search.controller.snapshot.nodes.single as SearchResultNode).result;

    expect(row.toString(), contains(dragon.tagId.value));
    expect(row.toString().length, lessThan(500));
  });

  test("rows of an older state are cleared when reading them again "
      "fails", () async {
    final search = await _search([dragon, goblin]);
    search.realm
      ..holdSaves = true
      ..answerReadCollection = (_) async =>
          skir.ReadCollectionResponse.createInternalError();

    search.rename(goblin, "Troll");
    await pumpEventQueue();

    expect(search.titles, isEmpty);
    expect(search.controller.snapshot.status, SearchSourceStatus.error);
  });

  test("a cancelled search neither answers nor follows edits until the next "
      "query", () async {
    final search = await _search([dragon, goblin]);
    search.realm.holdSaves = true;
    final emitted = <SearchSourceSnapshot>[];
    final subscription = search.source.snapshots.listen(emitted.add);
    addTearDown(subscription.cancel);
    search.controller.updateQuery("dragon");
    emitted.clear();
    search.source.cancel();
    final asked = search.reads.length;

    search.rename(goblin, "Dragon Slayer");
    await pumpEventQueue();
    expect(emitted, isEmpty);
    expect(search.reads, hasLength(asked));

    search.controller.triggerQuery();
    await pumpEventQueue();
    expect(search.titles, ["Dragon", "Dragon Slayer"]);
  });
}

skir.ReadCollectionResponse _stale(void Function() refused) {
  refused();
  return skir.ReadCollectionResponse.createStaleObservationError(
    actual: skir.AuthoringObservationId(value: "newer"),
  );
}

/// A search over a Realm holding [tags], once it answered [query].
Future<_Search> _search(List<Tag> tags, {String query = ""}) async {
  final world = testWorld([
    signedIn(ada, organization: acme),
    realm(tags: tags),
  ]);
  final editing = await world.openRealmEditing();
  final controller = world.realmSearch(query: query);
  await pumpEventQueue();
  return _Search(world, controller, editing, tags);
}

/// The search of [query] in [place] of the Realm that [content] seeds.
Future<_Search> _inPlace(String query, SearchPlace place, Trait content) async {
  final world = testWorld([signedIn(ada, organization: acme), content]);
  await world.openRealmEditing();
  final controller = world.realmSearch(query: query, place: place);
  await pumpEventQueue();
  return _Search(world, controller);
}

/// [count] tags named "Monster 100" and on, in the order the Realm finds them.
List<Tag> _monsters(int count) => [
  for (var index = 0; index < count; index++) tag(_monster(index)),
];

String _monster(int index) => "Monster ${100 + index}";

List<String> _numbered(int from, int until) => [
  for (var index = from; index < until; index++) _monster(index),
];

final class _Search {
  _Search(this.world, this.controller, [this.editing, this.tags = const []]);

  final World world;
  final SourceController controller;
  final RealmEditing? editing;
  final List<Tag> tags;

  FakeRealm get realm => world.requireRealm;

  List<skir.ReadCollectionRequest> get reads => realm.collectionReads;

  RealmAuthoringSearchSource get source =>
      controller.source as RealmAuthoringSearchSource;

  /// Where each read started.
  List<int> get ranges => [for (final read in reads) read.range.from];

  List<SearchResult> get _results => [
    for (final node in controller.snapshot.nodes.whereType<SearchResultNode>())
      node.result,
  ];

  /// How many rows each gap stands for.
  List<int> get gaps => [
    for (final gap in controller.snapshot.nodes.whereType<SearchGapNode>())
      gap.count,
  ];

  /// Has a list show the tags [from] until [until] while it keeps [kept].
  void show(int from, int until, {Set<int> kept = const {}}) => source.demand(
    SearchDemand(
      visible: {for (final tag in tags.getRange(from, until)) tag.tagId.value},
      kept: {for (final index in kept) tags[index].tagId.value},
    ),
  );

  /// Has the Realm answer the next read only once the returned call is made,
  /// with what it was asked then. Later reads are answered at once.
  void Function() holdNextRead() {
    final answer = Completer<skir.ReadCollectionResponse>();
    late final skir.ReadCollectionRequest held;
    realm.answerReadCollection = (request) {
      held = request;
      realm.answerReadCollection = null;
      return answer.future;
    };
    return () => answer.complete(realm.readCollection(held));
  }

  /// Asks for the waiting order, as the button of its notice does.
  void askNewOrder() => source.demand(
    SearchDemand(visible: {for (final id in ids) id.value}, newOrder: true),
  );

  /// The notice that a new order waits.
  SearchGuidance? get orderNotice => controller.snapshot.guidance
      .where((guidance) => guidance.id == "realm.authoring.order")
      .firstOrNull;

  /// Has a list show the gap at range [index].
  void showGap(int index) =>
      source.demand(SearchDemand(visible: {"realm.authoring.gap:$index"}));

  List<String?> get titles => [for (final result in _results) result.title];

  List<skir.ResourceId> get ids => [
    for (final result in _results)
      (result.payload as AuthoringSearchResultPayload).id,
  ];

  void edit(void Function(AuthoringEdit edit) change) => editing!
      .edit(
        label: "Edit",
        policy: EditorCommitPolicy.applyResource,
        apply: change,
      )
      .requireAccepted();

  void rename(Tag tag, String name) => edit(
    (edit) => edit.set(
      authoredFieldLocation(tag.tagId, ["name"]),
      skir.DataValue.wrapStringValue(name),
    ),
  );
}
