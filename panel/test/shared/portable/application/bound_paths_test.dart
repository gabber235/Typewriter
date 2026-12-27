import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The place of a field as a value of an event.
void main() {
  final text = skir.TypeUse.wrapScalar(skir.ScalarKind.text);
  final record = valueAt("resource:1", const []);

  PortableExpressionResult placeOf(
    List<String> fields, {
    skir.ValueLocation? location,
  }) =>
      PortableExpressionEvaluator.located(
        {
          configuredValueBindingId: PortableExpressionBinding(
            value: skir.DataValue.createRecord(fields: const []),
            location: location,
          ),
        },
        budget: skir.EvaluationBudget(maxSteps: 100, maxCollectionItems: 100),
      ).evaluate(
        skir.ExpressionNode.createBoundPath(
          input: skir.ExpressionInput(
            binding: configuredValueBindingId,
            path: valueAt("resource:1", fields).path,
          ),
          type: skir.TypeTemplate.wrapScalar(skir.ScalarKind.text),
        ),
      );

  test("an empty field has a place, which is named without reading it", () {
    final result =
        placeOf(["title"], location: record) as PortableExpressionAvailable;

    expect(result.value, valueAt("resource:1", ["title"]).toBoundPath(text));
    expect(result.reads, isEmpty);
  });

  test(
    "a field of a row or a map value is named by the identity of its row",
    () {
      for (final side in [null, skir.PathSegment.mapValue]) {
        final row = skir.ValueLocation(
          resource: record.resource,
          path: skir.ValuePath(
            segments: [
              skir.PathSegment.createField(name: "rows"),
              skir.PathSegment.createItem(id: skir.ItemId(value: "second")),
              ?side,
            ],
          ),
        );
        final result =
            placeOf(["title"], location: row) as PortableExpressionAvailable;

        expect(
          result.value,
          skir.ValueLocation(
            resource: row.resource,
            path: skir.ValuePath(
              segments: [
                ...row.path.segments,
                skir.PathSegment.createField(name: "title"),
              ],
            ),
          ).toBoundPath(text),
        );
      }
    },
  );

  test("a value of no saved resource, and a whole resource, have no place", () {
    expect(placeOf(["title"]), isA<PortableExpressionUnavailable>());
    expect(
      placeOf(const [], location: record),
      isA<PortableExpressionUnavailable>(),
    );
  });

  test("an event tells which field it fills", () {
    final title = valueAt("resource:1", ["title"]);
    skir.DataValue event(skir.DataValue into) => skir.DataValue.createRecord(
      fields: [
        skir.FieldValue(name: "text", value: textValue("hello")),
        skir.FieldValue(name: "into", value: into),
      ],
    );

    expect(event(title.toBoundPath(text)).destination, title);
    expect(event(textValue("title")).destination, isNull);
    expect(event(record.toBoundPath(text)).destination, isNull);
  });

  test("an event tells which field it fills from inside its values", () {
    final title = valueAt("resource:1", ["title"]);
    final place = title.toBoundPath(text);
    final id = skir.ItemId(value: "first");
    final items = [skir.ListItem(id: id, value: place)];
    final nested = [
      skir.DataValue.createNamed(
        actualType: skir.NamedTypeUse(
          definition: typeDefinition("Prompt"),
          arguments: const [],
        ),
        payload: skir.DataValue.createRecord(
          fields: [skir.FieldValue(name: "into", value: place)],
        ),
      ),
      skir.DataValue.createListValue(items: items),
      skir.DataValue.createSetValue(items: items),
      skir.DataValue.createMapValue(
        rows: [skir.MapRow(id: id, key: textValue("name"), value: place)],
      ),
      skir.DataValue.createMapValue(
        rows: [skir.MapRow(id: id, key: place, value: textValue("name"))],
      ),
    ];

    for (final value in nested) {
      final event = skir.DataValue.createRecord(
        fields: [skir.FieldValue(name: "prompt", value: value)],
      );
      expect(event.destination, title, reason: "$value");
    }
  });
}
