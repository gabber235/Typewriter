import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A value the way a person reads it.
extension DataValueWords on skir.DataValue {
  /// [type] is what its field takes, which tells a color from a number.
  String describe(
    AuthoringDocument document, {
    skir.TypeUse? type,
  }) => switch (this) {
    final value when value.colorOf(type) != null =>
      value.colorOf(type)!.formatHex(includeAlpha: false),
    final value when value == skir.DataValue.unfilled => "Not filled in",
    final value when value == skir.DataValue.null_ => "Nothing",
    skir.DataValue_stringValueWrapper(:final value) =>
      value.isEmpty ? "Empty" : value,
    skir.DataValue_integerWrapper(:final value) => value,
    skir.DataValue_floatWrapper(:final value) => value.toString(),
    skir.DataValue_decimalWrapper(:final value) => value,
    skir.DataValue_booleanWrapper(:final value) => value ? "Yes" : "No",
    skir.DataValue_timestampWrapper(:final value) => value.toString(),
    // The type of a single value says nothing its field does not.
    skir.DataValue_namedWrapper(:final value)
        when value.payload is! skir.DataValue_recordWrapper =>
      value.payload.describe(document),
    skir.DataValue_namedWrapper(:final value) =>
      "${document.catalog.typeUseName(skir.TypeUse.wrapNamed(value.actualType))}: ${value.payload.describe(document)}",
    skir.DataValue_recordWrapper(:final value) =>
      value.fields
          .map(
            (field) =>
                "${field.name.titleCase()}: ${field.value.describe(document)}",
          )
          .join("\n"),
    skir.DataValue_listValueWrapper(:final value) =>
      value.items.map((item) => item.value.describe(document)).join("\n"),
    skir.DataValue_setValueWrapper(:final value) =>
      value.items.map((item) => item.value.describe(document)).join("\n"),
    skir.DataValue_linkWrapper(:final value) => value.target.resource.label(
      document,
    ),
    skir.DataValue_typeUseWrapper(:final value) => document.catalog.typeUseName(
      value,
    ),
    skir.DataValue_valueLocationWrapper(:final value) =>
      "${value.resource.label(document)}${value.path.diagnosticLabel.substring(1)}",
    skir.DataValue_bytesWrapper(:final value) => value.toBase16(),
    skir.DataValue_mapValueWrapper(:final value) =>
      value.rows
          .map(
            (row) =>
                "${row.key.describe(document)} = ${row.value.describe(document)}",
          )
          .join("\n"),
    _ => "Unavailable value",
  };
}

extension DataValueSwatch on skir.DataValue {
  /// The color this is, when [type] or the value itself says that it is one.
  Color? colorOf(skir.TypeUse? type) {
    final color = expressionColorUse.definition;
    return switch (this) {
      skir.DataValue_namedWrapper(:final value)
          when value.actualType.definition == color =>
        value.payload.asColorOrNull,
      skir.DataValue_integerWrapper() => switch (type.withoutNullableWrappers) {
        skir.TypeUse_namedWrapper(:final value)
            when value.definition == color =>
          asColorOrNull,
        _ => null,
      },
      _ => null,
    };
  }
}

extension FieldTypeIn on AuthoringDocument {
  /// What the value at [at] may be, as far as the definitions say.
  skir.TypeUse? typeAt(skir.ValueLocation at) {
    final record = resource(at.resource);
    return record == null
        ? null
        : catalog.valueTypeAt(record.configuration, at.path);
  }
}

extension ResourceWords on skir.ResourceId {
  String label(AuthoringDocument document) =>
      resourceAppearanceIn(document.catalog, document, this)?.label ??
      "Removed resource";
}
