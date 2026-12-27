import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final monster = tag("Monster");
  final arena = reportedRow("arena", servers: [reportedOn("Lobby")]);

  Future<(FakeRealm, RealmEditing, RealmReportedRows)> reading() async {
    final world = testWorld([
      signedIn(ada, organization: acme),
      realm(tags: [monster]),
    ]);
    final editing = await world.openRealmEditing();
    final realmDouble = world.requireRealm..holdSaves = true;
    final rows = RealmReportedRows(
      editing: editing,
      read: realmDouble.commands.readCollection,
      type: reportedTestType,
    );
    addTearDown(rows.dispose);
    return (realmDouble, editing, rows);
  }

  test("a search asks the Realm for the reported values of the type and keeps "
      "what the servers say", () async {
    final (realm, _, rows) = await reading();
    realm.answerReadCollection = (_) async =>
        _answer([arena], guidance: "Survival never reported.");

    rows.search("are");
    await pumpEventQueue();

    final request = realm.collectionReads.single;
    expect(
      request.source,
      skir.CollectionReadSource.createReported(
        type: reportedTestType,
        only: null,
      ),
    );
    expect(request.search, "are");
    expect(request.among, isNull);
    expect(rows.found, [arena.key]);
    expect(rows.rowOf(arena.key), arena);
    expect(rows.guidance, "Survival never reported.");

    rows.cancel();
    expect(rows.rowOf(arena.key), isNull);
    expect(rows.guidance, isNull);
  });

  test("a value that keeps its place tells the newest facts", () async {
    final (realm, editing, rows) = await reading();
    realm.answerReadCollection = (_) async => _answer([arena]);
    rows.search("");
    await pumpEventQueue();

    final refused = reportedRow(
      "arena",
      servers: [reportedOn("Lobby", says: skir.ServerFact.missing)],
      refusal: "Does not exist on Lobby.",
    );
    realm.answerReadCollection = (_) async => _answer([refused]);
    editing
        .edit(
          label: "Rename",
          policy: EditorCommitPolicy.applyResource,
          apply: (edit) => edit.set(
            authoredFieldLocation(monster.tagId, ["name"]),
            skir.DataValue.wrapStringValue("Beast"),
          ),
        )
        .requireAccepted();
    await pumpEventQueue();

    expect(rows.found, [arena.key]);
    expect(rows.rowOf(arena.key), refused);
  });

  test("confirming a value asks for exactly that value", () async {
    final (realm, _, rows) = await reading();
    realm.answerReadCollection = (_) async => _answer([arena]);
    expect(await rows.confirm(arena.key), arena);

    final request = realm.collectionReads.single;
    expect(
      request.source,
      skir.CollectionReadSource.createReported(
        type: reportedTestType,
        only: [arena.key],
      ),
    );
    expect(request.search, isEmpty);

    realm.answerReadCollection = (_) async => _answer([]);
    expect(await rows.confirm(arena.key), isNull);
  });

  test("an answer that holds resources is no answer", () async {
    final (realm, _, rows) = await reading();
    realm.answerReadCollection = (_) async =>
        skir.ReadCollectionResponse.createRows(rows: const [], total: 0);

    rows.search("");
    await pumpEventQueue();

    expect(rows.failure, contains("unknown answer"));
    expect(rows.found, isEmpty);
  });
}

skir.ReadCollectionResponse _answer(
  List<skir.ReportedRow> rows, {
  String? guidance,
}) => skir.ReadCollectionResponse.createReported(
  rows: rows,
  total: rows.length,
  guidance: guidance,
);
