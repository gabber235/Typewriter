import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  skir.DataValue text(String value) => skir.DataValue.wrapStringValue(value);
  skir.DataValue record(Map<String, skir.DataValue> fields) =>
      skir.DataValue.createRecord(
        fields: [
          for (final MapEntry(:key, :value) in fields.entries)
            skir.FieldValue(name: key, value: value),
        ],
      );
  skir.DataValue list(Map<String, skir.DataValue> items) =>
      skir.DataValue.createListValue(
        items: [
          for (final MapEntry(:key, :value) in items.entries)
            skir.ListItem(
              id: skir.ItemId(value: key),
              value: value,
            ),
        ],
      );
  skir.AuthoringRecord resource(Map<String, skir.DataValue> fields) =>
      (skir.AuthoringRecord.defaultInstance.toMutable()
            ..fields = [
              for (final MapEntry(:key, :value) in fields.entries)
                skir.FieldValue(name: key, value: value),
            ])
          .toFrozen();
  List<(String, skir.DataValue?, skir.DataValue?)> found(
    Map<String, skir.DataValue> before,
    Map<String, skir.DataValue> now,
  ) => [
    for (final it in differencesBetween(resource(before), resource(now)))
      (it.names.join(", "), it.before, it.after),
  ];

  test("only the fields that changed are told, as deep as they go", () {
    expect(
      found(
        {
          "title": text("Old"),
          "same": text("Same"),
          "style": record({"color": text("red"), "size": text("big")}),
        },
        {
          "title": text("New"),
          "same": text("Same"),
          "style": record({"color": text("blue"), "size": text("big")}),
        },
      ),
      [
        ("Title", text("Old"), text("New")),
        ("Style, Color", text("red"), text("blue")),
      ],
    );
  });

  test("an item added in the middle leaves the others alone", () {
    final differences = differencesBetween(
      resource({
        "lines": list({"a": text("One"), "c": text("Three")}),
      }),
      resource({
        "lines": list({"a": text("One"), "b": text("Two"), "c": text("Three")}),
      }),
    );
    expect(differences.single.names, ["Lines 2"]);
    expect(differences.single.field, "Lines");
    expect(differences.single.before, isNull);
    expect(differences.single.after, text("Two"));
  });

  test("another order is one change of the whole list", () {
    final before = list({"a": text("One"), "b": text("Two")});
    final now = list({"b": text("Two"), "a": text("One")});
    expect(found({"lines": before}, {"lines": now}), [("Lines", before, now)]);
  });

  test("fields come and go", () {
    expect(found({"gone": text("x")}, {"added": text("y")}), [
      ("Added", null, text("y")),
      ("Gone", text("x"), null),
    ]);
  });

  test("what is new or gone tells every field that is filled in", () {
    final whole = resource({
      "title": text("Arrival"),
      "note": text(""),
      "place": record({"x": text("1"), "note": text("")}),
      "lines": list({
        "a": record({"text": text("Hello")}),
        "b": text("Bye"),
      }),
    });
    final told = [
      ("Title", text("Arrival")),
      ("Place, X", text("1")),
      ("Lines 1, Text", text("Hello")),
      ("Lines 2", text("Bye")),
    ];

    expect([
      for (final it in fieldsAdded(whole)) (it.names.join(", "), it.after!),
    ], told);
    expect([
      for (final it in fieldsRemoved(whole)) (it.names.join(", "), it.before!),
    ], told);
  });
}
