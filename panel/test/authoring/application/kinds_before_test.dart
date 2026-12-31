import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _resource = "resource:1";
final _look = valueAt(_resource, ["look"]);
final _inner = valueAt(_resource, ["look", "inner"]);

skir.DataValue _kind(String name, Map<String, skir.DataValue> fields) =>
    namedRecordOf(namedTypeUse(name), fields);

const _untouched = "resource:2";

/// A resource whose look is Round, with an inner value that is Plain, and one
/// that never said its look. Round is what a look starts as.
final _saved = authoredDoc(
  [
    authoredRecord(_resource, {
      "name": textValue("Original"),
      "look": _kind("Round", {
        "size": textValue("3"),
        "inner": _kind("Plain", {"text": textValue("saved")}),
      }),
    }, type: typeUse("Owner")),
    authoredRecord(_untouched, {
      "name": textValue("Untouched"),
    }, type: typeUse("Owner")),
  ],
  catalog: authoredCatalog([
    declaredRecord(
      "Owner",
      fields: {"name": skir.ScalarKind.text, "look": "Look"},
      fallbacks: {"look": _kind("Round", const {})},
    ),
    declaredRecord("Look", open: true),
    for (final (name, field) in [("Round", "size"), ("Square", "side")])
      declaredRecord(
        name,
        fields: {field: skir.ScalarKind.text, "inner": "Inner"},
        fallbacks: {field: textValue("0"), "inner": _kind("Plain", const {})},
        parents: ["Look"],
      ),
    declaredRecord("Inner", open: true),
    for (final name in ["Plain", "Fancy"])
      declaredRecord(
        name,
        fields: {"text": skir.ScalarKind.text},
        fallbacks: {"text": textValue("")},
        parents: ["Inner"],
      ),
  ]),
).document;

void main() {
  late RealmEditing editing;
  late RealmEditingBinding form;
  late FakeRealm realm;

  setUp(() async {
    final world = testWorld(adaServing(_saved));
    realm = world.requireRealm;
    editing = await world.openRealmEditing();
    form = editing.form(
      skir.ResourceId(value: _resource),
      policy: EditorCommitPolicy.applyResource,
    );
  });

  /// Makes the value at [at] a [next], as the choice of a kind does.
  void become(skir.ValueLocation at, skir.DataValue next) {
    final before = form.leaveKind(at, next: next.authoredActualType!);
    form
        .edit(
          label: "Choose form",
          apply: (edit) =>
              before == null ? edit.set(at, next) : before.putBack(edit, at),
        )
        .requireAccepted();
  }

  void write(skir.ValueLocation at, String text) => form
      .edit(label: "Write", apply: (edit) => edit.set(at, textValue(text)))
      .requireAccepted();

  String? text(List<String> path) =>
      editing.document.valueAt(valueAt(_resource, path))?.authoredString;

  final round = _kind("Round", const {});
  final square = _kind("Square", {"side": textValue("0")});

  test("what a kind held comes back, and then nothing waits", () {
    become(_look, square);
    become(_look, round);

    expect(editing.document.entries, _saved.entries);
    expect(form.dirty, isFalse);
  });

  test("a kind that was edited after switching comes back as it was left", () {
    become(_look, square);
    write(valueAt(_resource, ["look", "side"]), "7");
    become(_look, round);
    expect(form.dirty, isFalse);

    become(_look, square);
    expect(text(["look", "side"]), "7");
    write(valueAt(_resource, ["look", "side"]), "8");
    become(_look, round);
    become(_look, square);
    expect(text(["look", "side"]), "8");
  });

  test("a value inside another comes back, but not inside another kind", () {
    final fancy = _kind("Fancy", {"text": textValue("new")});
    final plain = _kind("Plain", {"text": textValue("fresh")});
    become(_inner, fancy);
    become(_inner, plain);
    expect(text(["look", "inner", "text"]), "saved");

    become(_look, _kind("Square", {"inner": fancy}));
    become(_inner, plain);
    expect(text(["look", "inner", "text"]), "fresh");
  });

  test("what someone else saved meanwhile comes back, not what was there "
      "before", () async {
    become(_look, square);
    realm.remoteChange(
      (edit) => edit.set(valueAt(_resource, ["look", "size"]), textValue("4")),
    );
    await editing.eventually(
      () => form.phase,
      (phase) => phase is EditGroupConflict<AuthoringDocument>,
      description: "the other kind in conflict with the change to the first",
    );
    editing
        .resolveConflict(
          await editing.refreshedConflictReview(form.editingGroup),
          AuthoringConflictChoice.keepMine,
        )
        .requireAccepted();

    become(_look, round);

    expect(text(["look", "size"]), "4");
  });

  test("what was remembered is gone once someone else saved the value, also "
      "when that is no longer there", () async {
    Future<void> elsewhere(skir.DataValue look) async {
      realm.remoteChange((edit) => edit.set(_look, look));
      await editing.eventually(
        () => editing.document.valueAt(_look),
        (value) => value == look,
        description: "what someone else saved",
      );
    }

    final original = _saved.valueAt(_look)!;
    become(_look, square);
    write(valueAt(_resource, ["look", "side"]), "7");
    become(_look, round);
    expect(form.dirty, isFalse);

    await elsewhere(_kind("Round", {"size": textValue("4")}));
    await elsewhere(_kind("Square", {"side": textValue("9")}));
    become(_look, round);
    expect(text(["look", "size"]), isNot("3"));
    expect(form.discard(), isTrue);

    await elsewhere(original);
    become(_look, square);
    expect(text(["look", "side"]), isNot("7"));
  });

  test(
    "what someone else saved elsewhere leaves what was remembered",
    () async {
      become(_look, square);
      write(valueAt(_resource, ["look", "side"]), "7");
      become(_look, round);

      realm.remoteChange(
        (edit) => edit.set(valueAt(_resource, ["name"]), textValue("Theirs")),
      );
      await editing.eventually(
        () => text(["name"]),
        (name) => name == "Theirs",
        description: "the name someone else saved",
      );
      become(_look, square);

      expect(text(["look", "side"]), "7");
    },
  );

  test("a value nobody filled in is not filled in again", () {
    final id = skir.ResourceId(value: _untouched);
    form = editing.form(id, policy: EditorCommitPolicy.applyResource);
    final look = valueAt(_untouched, ["look"]);

    become(look, square);
    expect(form.dirty, isTrue);
    become(look, round);

    expect(editing.document.resource(id), _saved.resource(id));
    expect(form.dirty, isFalse);
  });

  for (final applied in [true, false]) {
    test("${applied ? "Apply" : "Discard"} forgets what a kind held", () async {
      become(_look, square);
      write(valueAt(_resource, ["look", "side"]), "7");
      if (!applied) {
        expect(form.discard(), isTrue);
        become(_look, square);
        expect(text(["look", "side"]), "0");
        return;
      }
      await form.save();
      expect(form.dirty, isFalse);
      become(_look, round);
      expect(text(["look", "size"]), isNot("3"));
    });
  }
}
