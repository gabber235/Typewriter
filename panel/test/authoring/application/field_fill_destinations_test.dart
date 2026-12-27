import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// A server fills one value inside a list or a map and leaves the rest alone.
void main() {
  skir.DataValue step(String name) =>
      namedRecordOf(typeUse("Step"), {"name": textValue(name)});
  final first = skir.ItemId(value: "first");
  final second = skir.ItemId(value: "second");

  final document = authoredDoc(
    [
      authoredRecord("quest", {
        "steps": typedValue(
          "Steps",
          skir.DataValue.createListValue(
            items: [
              skir.ListItem(id: first, value: step("One")),
              skir.ListItem(id: second, value: step("Two")),
            ],
          ),
        ),
        "guides": typedValue(
          "Guides",
          skir.DataValue.createMapValue(
            rows: [
              skir.MapRow(id: first, key: step("Key"), value: step("One")),
              skir.MapRow(id: second, key: step("Other"), value: step("Two")),
            ],
          ),
        ),
      }, type: typeUse("Quest")),
    ],
    catalog: authoredCatalog([
      declaredRecord("Quest", fields: {"steps": "Steps", "guides": "Guides"}),
      declaredRecord("Step", fields: {"name": skir.ScalarKind.text}),
      declaredCollection("Steps", "Step"),
      declaredMap("Guides", key: "Step", value: "Step"),
    ]),
  ).document;

  /// The name inside [row] of the field [field], below [side] of a map row.
  skir.ValueLocation nameIn(
    String field,
    skir.ItemId row, [
    skir.PathSegment? side,
  ]) => skir.ValueLocation(
    resource: skir.ResourceId(value: "quest"),
    path: skir.ValuePath(
      segments: [
        skir.PathSegment.createField(name: field),
        skir.PathSegment.createItem(id: row),
        ?side,
        skir.PathSegment.createField(name: "name"),
      ],
    ),
  );

  final names = [
    nameIn("steps", first),
    nameIn("steps", second),
    nameIn("guides", first, skir.PathSegment.mapKey),
    nameIn("guides", first, skir.PathSegment.mapValue),
    nameIn("guides", second, skir.PathSegment.mapKey),
    nameIn("guides", second, skir.PathSegment.mapValue),
  ];

  List<String?> namesOf(AuthoringDocument document) => [
    for (final name in names)
      switch (document.read(name)) {
        PortablePathValue(:final value) => value.authoredString,
        _ => null,
      },
  ];

  for (final (index, name) in [
    (1, "a list row"),
    (2, "the key of a map row"),
    (5, "the value of a map row"),
  ]) {
    test("$name is filled and taken back on its own", () async {
      final into = names[index];
      final world = testWorld(adaServing(document));
      final realm = world.requireRealm;
      final editing = await world.openRealmEditing();
      final fills = world.watch(fieldFillsProvider(realm.scope)).read();
      final asked = <skir.EmitEventRequest_Edit>[];
      world.requireEngines.answerEdit = (edit) {
        asked.add(edit);
        final at = edit.ask.event.destination!;
        return skir.FieldEditOutcome.createCommitted(
          commit: realm.fill(at, textValue("Steve")),
          at: at,
        );
      };
      final before = namesOf(document);

      final filled = await fills.fill(
        skir.DataValue.createRecord(
          fields: [
            skir.FieldValue(
              name: "into",
              value: into.toBoundPath(
                skir.TypeUse.wrapScalar(skir.ScalarKind.text),
              ),
            ),
          ],
        ),
        into: into,
        target: skir.EventTarget.single,
      ) as FieldFilled;

      expect(filled.at, into);
      expect(asked.single.ask.basis.expectations, isNotEmpty);
      expect(namesOf(editing.document), [...before]..[index] = "Steve");

      expect(await fills.undo(filled), isNull);
      expect(namesOf(editing.document), before);
    });
  }
}
