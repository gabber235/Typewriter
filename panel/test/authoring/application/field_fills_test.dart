import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// A field a server fills for the user, up to the engines and the Realm.
void main() {
  final fixture = AuthoredDraft.titled();
  final title = authoredFieldLocation(fixture.resource, ["title"]);
  final event = skir.DataValue.createRecord(
    fields: [
      skir.FieldValue(
        name: "into",
        value: title.toBoundPath(skir.TypeUse.wrapScalar(skir.ScalarKind.text)),
      ),
    ],
  );

  late World world;
  late FakeRealm realm;
  late RealmEditing editing;
  late FieldFills fills;
  late List<skir.EmitEventRequest_Edit> asked;

  String? titleIn(AuthoringDocument document) => document
      .resource(fixture.resource)
      ?.authoredField("title")
      ?.authoredString;

  Future<FieldFillResult> fill() =>
      fills.fill(event, into: title, target: skir.EventTarget.single);

  /// Saves "Steve" the way the panel engine does.
  skir.AuthoringCommitId save() => realm.fill(title, textValue("Steve"));

  /// Answers each ask with the next of [answers].
  void answer(List<skir.FieldEditOutcome Function()> answers) {
    final remaining = [...answers];
    world.requireEngines.answerEdit = (edit) {
      asked.add(edit);
      return remaining.removeAt(0)();
    };
  }

  skir.FieldEditOutcome saved() =>
      skir.FieldEditOutcome.createCommitted(commit: save(), at: title);

  /// Answers what became of an ask with [reply], and gives the questions.
  List<skir.QueryAuthoringSubmissionRequest> settle(
    skir.QueryAuthoringSubmissionResponse Function() reply,
  ) {
    final questions = <skir.QueryAuthoringSubmissionRequest>[];
    final operation =
        AuthoringSubmissionQueryRouteNats(
          skir.QueryAuthoringSubmissionRequest.defaultInstance,
        ).operation(
          userId: world.container.read(userIdProvider).requireValue!,
          organizationId: realm.scope.organizationId,
          realmId: realm.scope.realmId,
        );
    world.nats.registerHandler(operation.subject, (bytes) {
      questions.add(
        skir.QueryAuthoringSubmissionRequest.serializer.fromBytes(bytes),
      );
      return operation.responseSerializer.toBytes(reply());
    });
    return questions;
  }

  setUp(() async {
    world = testWorld(fixture.served);
    realm = world.requireRealm;
    editing = await world.openRealmEditing();
    fills = world.watch(fieldFillsProvider(realm.scope)).read();
    asked = [];
  });

  test("a filled field shows for the user, who can take it back", () async {
    answer([saved]);

    final filled = await fill() as FieldFilled;
    expect(filled.at, title);
    expect(filled.place, startsWith("title of "));
    expect(titleIn(editing.document), "Steve");
    expect(asked.single.ask.basis.expectations, isNotEmpty);

    expect(await fills.undo(filled), isNull);
    expect(titleIn(editing.document), "Original");
    expect(realm.undone, [filled.commit]);
  });

  test("a filled field is undone and done again like any other edit", () async {
    answer([saved]);
    await fill();
    final history = world.watch(realmUndoProvider(realm.scope)).read();

    expect(await history.take(HistoryStep.undo), isNull);
    expect(titleIn(editing.document), "Original");
    expect(await history.take(HistoryStep.redo), isNull);
    expect(titleIn(editing.document), "Steve");
  });

  test(
    "a change someone made since the fill stays when it is undone",
    () async {
      answer([saved]);
      final filled = await fill() as FieldFilled;
      realm.remoteChange((edit) => edit.set(title, textValue("Remote")));

      expect(await fills.undo(filled), startsWith("Cannot undo: "));
      expect(titleIn(realm.document), "Remote");
    },
  );

  test(
    "what the user typed in the field is saved before a server is asked",
    () async {
      editing.setText("Type", title, "Typed").requireAccepted();
      String? before;
      answer([
        () {
          before = titleIn(realm.document);
          return saved();
        },
      ]);

      expect(await fill(), isA<FieldFilled>());
      expect(before, "Typed");
      expect(titleIn(editing.document), "Steve");
      expect(editing.hasPendingWork, isFalse);
    },
  );

  test("a draft of the field is kept and nothing is asked", () async {
    editing
        .setText(
          "Draft",
          title,
          "Draft",
          policy: EditorCommitPolicy.applyResource,
        )
        .requireAccepted();
    answer(const []);

    final refused = await fill() as FieldNotFilled;
    expect(refused.message, contains("not saved yet"));
    expect(asked, isEmpty);
    expect(titleIn(editing.document), "Draft");
    expect(titleIn(realm.document), "Original");
  });

  for (final (name, outcome, reason) in [
    (
      "a field someone changed meanwhile",
      skir.FieldEditOutcome.wrapConflict(const []),
      "Someone changed the field meanwhile",
    ),
    (
      "a server without a value",
      skir.FieldEditOutcome.createUnavailable(
        code: "nothing_held",
        message: "The player holds nothing",
      ),
      "The player holds nothing",
    ),
    (
      "a user who may not edit",
      skir.FieldEditOutcome.createDenied(
        code: "denied",
        message: "You may not edit this Realm",
      ),
      "You may not edit this Realm",
    ),
  ]) {
    test("$name leaves the field and says why", () async {
      answer([() => outcome]);

      final refused = await fill() as FieldNotFilled;
      expect(refused.message, contains("title of "));
      expect(refused.message, contains(reason));
      expect(asked, hasLength(1));
      expect(titleIn(editing.document), "Original");
    });
  }

  test(
    "a value saved without an answer is found and not asked for again",
    () async {
      late skir.AuthoringCommitId commit;
      answer([
        () {
          commit = save();
          return skir.FieldEditOutcome.uncertain;
        },
      ]);
      final questions = settle(
        () => skir.QueryAuthoringSubmissionResponse.wrapCommitted(
          (skir.AuthoringCommit.defaultInstance.toMutable()..id = commit)
              .toFrozen(),
        ),
      );

      final filled = await fill() as FieldFilled;
      expect(filled.commit, commit);
      expect(asked, hasLength(1));
      expect(questions.single.key, asked.single.ask.key);
      expect(questions.single.window, asked.single.ask.basis.window);
      expect(titleIn(editing.document), "Steve");
    },
  );

  // A value not committed yet may still arrive, and another gateway would ask
  // the server for a second one.
  for (final (name, reply) in [
    (
      "has not committed yet",
      skir.QueryAuthoringSubmissionResponse.notCommitted,
    ),
    (
      "can no longer tell about",
      skir.QueryAuthoringSubmissionResponse.unknownSubmissionError,
    ),
  ]) {
    test("an uncertain ask the Realm $name is never sent again", () async {
      answer([() => skir.FieldEditOutcome.uncertain]);
      final questions = settle(() => reply);

      final open = await fill() as FieldNotFilled;
      expect(open.message, startsWith("It is not confirmed whether title of "));
      expect(open.message, contains("Check it before you try again"));
      expect(asked, hasLength(1));
      expect(questions, hasLength(1));
      expect(titleIn(editing.document), "Original");
    });
  }
}
