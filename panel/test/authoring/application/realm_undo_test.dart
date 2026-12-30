import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _me = skir.PrincipalId(kind: "user", id: "me");
final _other = skir.PrincipalId(kind: "user", id: "other");

skir.AuthoringCommit _commit(
  String id, {
  String? undoes,
  skir.PrincipalId? by,
  bool changes = true,
}) => skir.AuthoringCommit(
  id: skir.AuthoringCommitId(value: id),
  position: 1,
  actor: skir.AuthoringActor(
    principal: by ?? _me,
    initiatedBy: null,
    participants: const [],
    filled: null,
  ),
  committedAt: DateTime.utc(2026),
  changes: [
    if (changes)
      skir.SavedChange(
        at: valueAt("resource:1", ["title"]),
        change: skir.SavedChangeKind.createValue(before: null, after: null),
      ),
  ],
  undoes: undoes == null ? null : skir.AuthoringCommitId(value: undoes),
);

void main() {
  final a = _commit("a");
  final b = _commit("b");
  final undoB = _commit("undo b", undoes: "b");
  final redoB = _commit("redo b", undoes: "undo b");
  final undoA = _commit("undo a", undoes: "a");
  // Each history newest first, with the commit an undo and a redo reverse.
  for (final (name, history, undo, redo) in [
    ("nothing saved", <skir.AuthoringCommit>[], null, null),
    ("the latest change", [b, a], "b", null),
    ("an undone change", [undoB, b, a], "a", "undo b"),
    ("a change done again", [redoB, undoB, b, a], "redo b", null),
    ("every change undone", [undoA, undoB, b, a], null, "undo a"),
    (
      "one of two undone changes done again",
      [_commit("redo a", undoes: "undo a"), undoA, undoB, b, a],
      "redo a",
      "undo b",
    ),
    ("a new change after an undo", [_commit("c"), undoB, b, a], "c", null),
    (
      "what others saved, and a save without changes",
      [_commit("theirs", by: _other), _commit("empty", changes: false), a],
      "a",
      null,
    ),
    ("an undo of a forgotten change", [undoB], null, "undo b"),
  ]) {
    test("$name decides what undo and redo reverse", () {
      String? reversed(HistoryStep step) =>
          switch (history.stepOf(_me, step, complete: true)) {
            HistoryStepFound(:final commit) => commit.id.value,
            _ => null,
          };
      expect(reversed(HistoryStep.undo), undo);
      expect(reversed(HistoryStep.redo), redo);
    });
  }

  test("an undo whose change is not read yet needs older commits", () {
    expect(
      [undoB].stepOf(_me, HistoryStep.redo, complete: false),
      isA<HistoryStepNeedsOlder>(),
    );
  });

  group("in a Realm", () {
    final target = skir.ResourceId(value: "resource:2");
    final rows = valueAt("resource:1", ["rows"]);
    final first = skir.ItemId(value: "first");
    final reference = skir.ItemId(value: "reference");
    final document = authoredDoc(
      [
        authoredRecord("resource:1", {
          "rows": skir.DataValue.createListValue(
            items: [
              skir.ListItem(
                id: first,
                value: namedRecordOf(skir.formulaUse, {
                  "source": textValue("Speed"),
                  "references": skir.DataValue.createListValue(
                    items: [
                      skir.ListItem(
                        id: reference,
                        value: skir.DataValue.createLink(
                          endpoint: skir.EndpointId(value: "reference.source"),
                          target: skir.LinkTarget(
                            resource: target,
                            opposite: null,
                            inlet: null,
                          ),
                        ),
                      ),
                    ],
                  ),
                }),
              ),
              skir.ListItem(
                id: skir.ItemId(value: "second"),
                value: formulaOf(textValue("1")),
              ),
            ],
          ),
        }),
        authoredRecord(target, const {}),
      ],
      links: [
        skir.LinkProjection(
          contract: skir.RelationId(value: "reference"),
          first: rows.resource,
          second: target,
          firstLocation: skir.ValuePath(
            segments: [
              ...rows.path.segments,
              skir.PathSegment.createItem(id: first),
              skir.PathSegment.createField(name: "references"),
              skir.PathSegment.createItem(id: reference),
            ],
          ),
          secondLocation: null,
          inlet: null,
        ),
      ],
    ).document;

    late World world;
    late RealmEditing editing;
    late RealmUndo undo;
    setUp(() async {
      world = testWorld(adaServing(document));
      editing = await world.openRealmEditing();
      undo = world.watch(realmUndoProvider(world.requireRealm.scope)).read();
      editing
          .edit(label: "Remove row", apply: (edit) => edit.remove(rows, first))
          .requireAccepted();
    });

    test("undoing a removed row that is not saved yet brings back the row and "
        "the links of its formula", () async {
      final removed = editing.document;
      expect(removed.links, isEmpty);

      expect(await undo.take(HistoryStep.undo), isNull);
      expect(editing.document.entries, document.entries);
      expect(editing.document.links, document.links);
      expect(editing.hasPendingWork, isFalse);

      expect(await undo.take(HistoryStep.redo), isNull);
      expect(editing.document.entries, removed.entries);
      expect(editing.document.links, isEmpty);
      expect(await undo.take(HistoryStep.redo), "There is nothing to redo");
    });

    test("a change someone else built on stays and says why", () async {
      expect(await editing.saveAutomatic(), isTrue);
      final realm = world.requireRealm
        ..remoteChange(
          (edit) =>
              edit.set(rows, skir.DataValue.createListValue(items: const [])),
        );
      final saved = realm.document;

      expect(
        await undo.take(HistoryStep.undo),
        allOf(startsWith("Cannot undo: "), endsWith("was changed since")),
      );
      expect(realm.document, saved);
      expect(realm.undone, isEmpty);
    });
  });
}
