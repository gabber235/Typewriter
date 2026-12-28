import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// [type] as a formula writes it, such as `List<Int>?`. The Realm says the same
/// names for what a formula gives.
String formulaTypeName(skir.TypeUse type, CheckedEditorCatalog catalog) {
  String name(skir.TypeUse type) => formulaTypeName(type, catalog);
  return switch (type) {
    skir.TypeUse_nullableWrapper(:final value) => "${name(value.value)}?",
    skir.TypeUse_scalarWrapper(:final value) => _scalarName(value),
    skir.TypeUse_functionWrapper(:final value) =>
      "(${value.parameters.map((it) => "${it.name}: ${name(it.type)}").join(", ")}) -> ${name(value.result)}",
    skir.TypeUse_namedWrapper(:final value) => _namedName(value, catalog),
    _ => "value",
  };
}

String _namedName(skir.NamedTypeUse type, CheckedEditorCatalog catalog) {
  final name = switch (type.definition.typeId) {
    skir.TypeId_memberWrapper(:final value) => value.name,
    skir.TypeId_qualifiedWrapper(:final value) => value.name.split(".").last,
    // A type someone made in the panel, which only its own name tells apart.
    _ => catalog.typeDefinitionName(type.definition),
  };
  final arguments = [
    for (final argument in type.arguments) formulaTypeName(argument, catalog),
  ];
  return arguments.isEmpty ? name : "$name<${arguments.join(", ")}>";
}

String _scalarName(skir.ScalarKind scalar) => switch (scalar) {
  skir.ScalarKind.text => "String",
  skir.ScalarKind.boolean => "Boolean",
  skir.ScalarKind.decimal => "Decimal",
  skir.ScalarKind.timestamp => "Instant",
  skir.ScalarKind.duration => "Duration",
  skir.ScalarKind.unit => "Unit",
  skir.ScalarKind.type => "Type",
  skir.ScalarKind.valueLocation => "Place",
  skir.ScalarKind_integerWrapper(:final value) => switch (value.width) {
    skir.IntegerWidth.signedThirtyTwo => "Int",
    skir.IntegerWidth.signedSixtyFour => "Long",
    _ => "number",
  },
  skir.ScalarKind_floatWrapper(:final value) => switch (value.width) {
    skir.FloatWidth.thirtyTwo => "Float",
    skir.FloatWidth.sixtyFour => "Double",
    _ => "number",
  },
  _ => "number",
};
