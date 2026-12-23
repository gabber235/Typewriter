import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final dragon = tag("Dragon");
  final goblin = tag("Goblin");
  final link = authoredFieldLocation(goblin.tagId, ["name"]);

  test("a further range is read once a list comes near it, and an edit keeps "
      "the rows until the new ones are complete", () async {
    final read = await _reading(_monsters(230));
    read.reader.search("monster");
    await pumpEventQueue();
    expect(read.names, _numbered(0, 100));
    expect(read.gaps, [100]);
    expect(read.reader.ranges.total, 230);

    read.show(0, 60);
    await pumpEventQueue();
    expect(read.starts, [0]);

    read
      ..show(70, 80)
      ..show(71, 81);
    expect(read.names, _numbered(0, 100));
    await pumpEventQueue();
    expect(read.names, _numbered(0, 200));
    expect(read.gaps, [30]);
    expect(read.starts, [0, 100]);

    read.rename(read.tags.first, "Monster 999");
    expect(read.reader.reading, isTrue);
    expect(read.shownIds, [for (final tag in read.tags.take(200)) tag.tagId]);
    await pumpEventQueue();
    expect(read.names, ["Monster 999", ..._numbered(1, 200)]);
    expect(read.starts.take(4), [0, 100, 0, 100]);
  });

  test("ranges far from the list are dropped, except the first and those with "
      "a row the list keeps", () async {
    final read = await _reading(_monsters(900));
    read.reader.search("monster");
    await pumpEventQueue();
    for (var first = 0; first < 880; first += 20) {
      read.show(first, first + 20, kept: {if (first > 260) 250});
      await pumpEventQueue();
    }

    expect(read.starts, [for (var from = 0; from < 900; from += 100) from]);
    expect(read.names, [..._numbered(0, 400), ..._numbered(700, 900)]);
    expect(read.gaps, [100, 100, 100]);
  });

  test("an unsaved edit during a read drops its answer and reads "
      "again", () async {
    final read = await _reading([dragon, goblin]);
    final first = Completer<skir.ReadCollectionResponse>();
    read.realm.answerReadCollection = (request) =>
        read.realm.collectionReads.length == 1
        ? first.future
        : Future.value(read.realm.readCollection(request));
    read.reader.search("dragon");
    await pumpEventQueue();

    read.rename(goblin, "Dragon Slayer");
    first.complete(
      read.realm.readCollection(read.realm.collectionReads.single),
    );
    await pumpEventQueue();

    expect(read.names, ["Dragon", "Dragon Slayer"]);
    expect(read.reader.reading, isFalse);
  });

  test("the answer to an earlier search is ignored", () async {
    final read = await _reading([dragon, goblin]);
    final late = Completer<skir.ReadCollectionResponse>();
    read.realm.answerReadCollection = (request) => request.search == "dragon"
        ? late.future
        : Future.value(read.realm.readCollection(request));
    read.reader
      ..search("dragon")
      ..search("goblin");
    await pumpEventQueue();

    late.complete(read.realm.readCollection(read.realm.collectionReads.first));
    await pumpEventQueue();

    expect(read.names, ["Goblin"]);
  });

  test("a read refused as old refreshes once and gives up on a second "
      "refusal", () async {
    final read = await _reading([dragon]);
    read.realm.answerReadCollection = (_) async =>
        skir.ReadCollectionResponse.createStaleObservationError(
          actual: skir.AuthoringObservationId(value: "newer"),
        );

    read.reader.search("");
    await pumpEventQueue();

    expect(read.realm.collectionReads, hasLength(2));
    expect(read.reader.failure, contains("keep changing"));
    expect(read.reader.reading, isFalse);
  });

  test("a failed further range keeps the found rows and is read again only "
      "after the list left it", () async {
    final read = await _reading(_monsters(150));
    read.reader.search("monster");
    await pumpEventQueue();
    read.realm.answerReadCollection = (_) async =>
        throw StateError("The link dropped");

    read.show(80, 90);
    await pumpEventQueue();
    read.show(85, 95);
    await pumpEventQueue();
    expect(read.names, _numbered(0, 100));
    expect(read.reader.failure, contains("The link dropped"));
    expect(read.starts, [0, 100]);

    read.realm.answerReadCollection = null;
    read
      ..show(40, 50)
      ..show(80, 90);
    await pumpEventQueue();
    expect(read.names, _numbered(0, 150));
    expect(read.reader.failure, isNull);
  });

  test("rows of an older state are cleared when reading them again "
      "fails", () async {
    final read = await _reading([dragon, goblin]);
    read.reader.search("");
    await pumpEventQueue();
    read.realm.answerReadCollection = (_) async =>
        throw StateError("The link dropped");

    read.rename(goblin, "Hobgoblin");
    await pumpEventQueue();

    expect(read.names, isEmpty);
    expect(read.reader.failure, contains("The link dropped"));
  });

  group("once a list showed the rows", () {
    test("values change in place and a new order waits until it is asked "
        "for", () async {
      final read = await _reading(_monsters(3));
      await read.search("monster");
      read
        ..show(0, 3)
        ..rename(read.tags.first, "Monster 999");
      await pumpEventQueue();
      expect(read.names, ["Monster 999", "Monster 101", "Monster 102"]);
      expect(read.reader.orderWaits, isTrue);
      expect(read.reader.reading, isFalse);

      read.askNewOrder();
      expect(read.names, ["Monster 101", "Monster 102", "Monster 999"]);
      expect(read.reader.orderWaits, isFalse);
    });

    test("a row that no longer belongs goes at once while an order "
        "waits", () async {
      final read = await _reading(_monsters(4));
      await read.search("monster");
      read
        ..show(0, 4)
        ..rename(read.tags.first, "Monster 999");
      await pumpEventQueue();

      read.rename(read.tags[2], "Goblin");
      await pumpEventQueue();

      expect(read.names, ["Monster 999", "Monster 101", "Monster 103"]);
      expect(read.reader.orderWaits, isTrue);
    });

    test("a row that moved out of the ranges that were read stays, and one "
        "that left goes", () async {
      final read = await _reading(_monsters(230));
      await read.search("monster");
      read
        ..show(0, 10)
        ..rename(read.tags[1], "Monster 999");
      await pumpEventQueue();
      expect(read.names.take(3), ["Monster 100", "Monster 999", "Monster 102"]);
      expect(read.reader.orderWaits, isTrue);
      final asked = read.realm.collectionReads.last;
      expect(asked.among, [read.tags[1].tagId]);
      expect(asked.search, "monster");

      read.rename(read.tags[2], "Goblin");
      await pumpEventQueue();
      expect(read.names.take(3), ["Monster 100", "Monster 999", "Monster 103"]);
      expect(read.reader.orderWaits, isTrue);
    });

    test("a kept row is found where it moved before the new order "
        "shows", () async {
      final read = await _reading(_monsters(450));
      await read.search("monster");
      read
        ..show(0, 10, kept: {5})
        ..rename(read.tags[5], "Monster 999");
      await pumpEventQueue();
      expect(read.reader.orderWaits, isTrue);

      read.askNewOrder(kept: {5});
      expect(read.names[5], "Monster 999", reason: "it is still looked for");
      await pumpEventQueue();

      expect(read.reader.orderWaits, isFalse);
      expect(read.names[5], "Monster 106");
      expect(read.names, contains("Monster 999"));
    });

    test("an order asked for during a read is not held back by its "
        "answer", () async {
      final read = await _reading(_monsters(3));
      await read.search("monster");
      read
        ..show(0, 3)
        ..rename(read.tags.first, "Monster 999");
      await pumpEventQueue();

      read
        ..rename(read.tags[1], "Monster 101 B")
        ..askNewOrder();
      expect(read.reader.reading, isTrue);
      await pumpEventQueue();

      expect(read.names, ["Monster 101 B", "Monster 102", "Monster 999"]);
      expect(read.reader.orderWaits, isFalse);
    });

    test("another search starts in its own order", () async {
      final read = await _reading(_monsters(3));
      await read.search("monster");
      read
        ..show(0, 3)
        ..rename(read.tags.first, "Monster 999");
      await pumpEventQueue();
      expect(read.reader.orderWaits, isTrue);

      await read.search("mon");

      expect(read.names, ["Monster 101", "Monster 102", "Monster 999"]);
      expect(read.reader.orderWaits, isFalse);
    });

    test("losing access takes the rows and the waiting order along", () async {
      final read = await _reading(_monsters(3));
      await read.search("monster");
      read
        ..show(0, 3)
        ..rename(read.tags.first, "Monster 999");
      await pumpEventQueue();
      expect(read.reader.orderWaits, isTrue);
      read.realm.answerReadCollection = (_) async =>
          throw _natsFailure(NatsFailureKind.permission);

      read.rename(read.tags.last, "Monster 000");
      await pumpEventQueue();

      expect(read.names, isEmpty);
      expect(read.reader.orderWaits, isFalse);
    });
  });

  for (final (failure, keepsRows) in [
    (_natsFailure(NatsFailureKind.permission), false),
    (_natsFailure(NatsFailureKind.timeout), true),
  ]) {
    test("$failure on a further range ${keepsRows ? "keeps" : "clears"} the "
        "found rows", () async {
      final read = await _reading(_monsters(150));
      read.reader.search("monster");
      await pumpEventQueue();
      read.realm.answerReadCollection = (_) async => throw failure;

      read.show(80, 90);
      await pumpEventQueue();

      expect(read.names, keepsRows ? _numbered(0, 100) : isEmpty);
      expect(read.gaps, keepsRows ? [50] : isEmpty);
      expect(read.reader.failure, contains("$failure"));
    });

    test("$failure while asking again for one target "
        "${keepsRows ? "keeps" : "clears"} the found rows", () async {
      final read = await _reading([dragon, goblin]);
      final targets = RealmLinkTargets(
        editing: read.editing,
        read: read.realm.commands.readCollection,
        link: link,
        collection: null,
      );
      addTearDown(targets.dispose);
      read.realm.answerReadCollection = (request) async =>
          _answerFor(request, among: [dragon.tagId]);
      targets.search("");
      await pumpEventQueue();
      expect(targets.found, [dragon.tagId]);
      read.realm.answerReadCollection = (_) async => throw failure;

      await expectLater(targets.stillOffers(dragon.tagId), throwsA(failure));

      expect(targets.found, keepsRows ? [dragon.tagId] : isEmpty);
    });
  }

  final refusal = [
    skir.AuthoringDiagnostic(
      code: "test",
      message: "The test refused",
      resource: null,
      path: null,
    ),
  ];
  for (final (answer, losesAccess) in [
    (
      skir.ReadCollectionResponse.createPermissionDeniedError(
        diagnostics: refusal,
      ),
      true,
    ),
    (
      skir.ReadCollectionResponse.createInvalidError(diagnostics: refusal),
      false,
    ),
  ]) {
    test("${answer.kind.name} on a further range "
        "${losesAccess ? "clears" : "keeps"} the found rows", () async {
      final read = await _reading(_monsters(150));
      await read.search("monster");
      read.realm.answerReadCollection = (_) async => answer;

      read.show(80, 90);
      await pumpEventQueue();

      expect(read.names, losesAccess ? isEmpty : _numbered(0, 100));
      expect(read.reader.lostAccess, losesAccess);
      expect(read.reader.failure, contains("The test refused"));
    });
  }

  test("asking again for one target reads the edits made since it was "
      "found", () async {
    final read = await _reading([dragon, goblin]);
    final targets = RealmLinkTargets(
      editing: read.editing,
      read: read.realm.commands.readCollection,
      link: link,
      collection: null,
    );
    addTearDown(targets.dispose);
    read.realm.answerReadCollection = (request) async => _answerFor(request);
    expect(await targets.stillOffers(dragon.tagId), isTrue);
    expect(read.realm.collectionReads.last.among, [dragon.tagId]);

    read.edit((edit) => edit.delete(dragon.tagId));

    expect(await targets.stillOffers(dragon.tagId), isFalse);
  });
}

NatsClientException _natsFailure(NatsFailureKind kind) =>
    NatsClientException(kind: kind, message: "test");

/// The resources asked for by name, or [among] when none are, without those the
/// sent edits remove.
skir.ReadCollectionResponse _answerFor(
  skir.ReadCollectionRequest request, {
  List<skir.ResourceId> among = const [],
}) {
  final rows = [
    for (final id in request.among ?? among)
      if (!request.context.overlay.removals.contains(id))
        skir.CollectionReadRow(key: skir.resourceIdValue(id), resource: null),
  ];
  return skir.ReadCollectionResponse.createRows(rows: rows, total: rows.length);
}

/// A reader of every resource of a Realm holding [tags], which holds saves.
Future<_Reading> _reading(List<Tag> tags) async {
  final world = testWorld([
    signedIn(ada, organization: acme),
    realm(tags: tags),
  ]);
  final editing = await world.openRealmEditing();
  final realmDouble = world.requireRealm..holdSaves = true;
  final reader = RealmCollectionReader(
    editing: editing,
    read: realmDouble.commands.readCollection,
    source: skir.CollectionReadSource.createResources(
      contexts: const [],
      roots: const [],
      target: null,
    ),
  );
  addTearDown(reader.dispose);
  return _Reading(realmDouble, editing, reader, tags);
}

/// [count] tags named "Monster 100" and on, in the order the Realm finds them.
List<Tag> _monsters(int count) => [
  for (final name in _numbered(0, count)) tag(name),
];

List<String> _numbered(int from, int until) => [
  for (var index = from; index < until; index++) "Monster ${100 + index}",
];

final class _Reading {
  const _Reading(this.realm, this.editing, this.reader, this.tags);

  final FakeRealm realm;
  final RealmEditing editing;
  final RealmCollectionReader reader;
  final List<Tag> tags;

  List<skir.ResourceId> get shownIds => reader.found;

  List<String> get names => [
    for (final id in shownIds)
      editing.document.catalog
          .appearanceOf(editing.document.resource(id)!)
          .label,
  ];

  /// How many rows each gap stands for.
  List<int> get gaps => [
    for (final gap
        in reader.ranges.nodes((_) => null).whereType<SearchGapNode>())
      gap.count,
  ];

  /// Where each read started.
  List<int> get starts => [
    for (final request in realm.collectionReads) request.range.from,
  ];

  /// Has a list show the tags [from] until [until] while it keeps [kept].
  void show(int from, int until, {Set<int> kept = const {}}) => reader.demand(
    SearchDemand(
      visible: {for (final tag in tags.getRange(from, until)) tag.tagId.value},
      kept: {for (final index in kept) tags[index].tagId.value},
    ),
  );

  Future<void> search(String text) {
    reader.search(text);
    return pumpEventQueue();
  }

  /// Asks for the waiting order, as the button of its notice does.
  void askNewOrder({Set<int> kept = const {}}) => reader.demand(
    SearchDemand(
      visible: {for (final id in shownIds) id.value},
      kept: {for (final index in kept) tags[index].tagId.value},
      newOrder: true,
    ),
  );

  void edit(void Function(AuthoringEdit edit) change) => editing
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
