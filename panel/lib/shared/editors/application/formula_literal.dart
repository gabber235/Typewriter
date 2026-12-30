import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The formula that gives exactly [value], or null when only a value that a
/// person fills in can say it, such as a record.
String? formulaGiving(skir.DataValue? value) => switch (value) {
  skir.DataValue_namedWrapper(value: skir.NamedValue(:final actualType))
      when actualType.definition == skir.varValueCase =>
    formulaGiving(value.authoredField("value")),
  skir.DataValue_booleanWrapper(:final value) => "$value",
  skir.DataValue_integerWrapper(:final value) ||
  skir.DataValue_decimalWrapper(:final value) => value,
  skir.DataValue_floatWrapper(:final value) when value.isFinite =>
    value == value.truncateToDouble() && value.abs() < 1e15
        ? "${value.toInt()}"
        : "$value",
  skir.DataValue_stringValueWrapper(:final value) => '"${_escaped(value)}"',
  _ => null,
};

String _escaped(String text) => text.replaceAllMapped(
  RegExp(r'[\\"$\n\r\t]'),
  (sign) => switch (sign[0]) {
    "\n" => r"\n",
    "\r" => r"\r",
    "\t" => r"\t",
    final sign => "\\$sign",
  },
);

/// The value of [type] that [source] is, or null when it has to be worked out,
/// gives another type or has a comment, which no value can keep.
skir.DataValue? valueGivenBy(String source, skir.TypeUse type) {
  final held = switch (type) {
    skir.TypeUse_nullableWrapper(:final value) => value.value,
    _ => type,
  };
  if (held is! skir.TypeUse_scalarWrapper) return null;
  final FormulaReading(:tokens, :syntax) = FormulaReading.of(source);
  if (syntax.comments.isNotEmpty) return null;
  final negative = tokens.firstOrNull?.kind == FormulaTokenKind.minus;
  final token = switch (tokens) {
    [final only] when !negative => only,
    [_, final number] when negative => number,
    _ => null,
  };
  if (token == null || token.problem != null) return null;
  final number = "${negative ? "-" : ""}${token.text}";
  return switch ((held.value, token.kind)) {
    (skir.ScalarKind.boolean, FormulaTokenKind.trueWord) when !negative =>
      skir.DataValue.wrapBoolean(true),
    (skir.ScalarKind.boolean, FormulaTokenKind.falseWord) when !negative =>
      skir.DataValue.wrapBoolean(false),
    (skir.ScalarKind.text, FormulaTokenKind.text) when !negative =>
      switch (token.pieces) {
        [] => skir.DataValue.wrapStringValue(""),
        [FormulaChars(:final text)] => skir.DataValue.wrapStringValue(text),
        _ => null,
      },
    (skir.ScalarKind_integerWrapper(), FormulaTokenKind.integer) =>
      skir.DataValue.wrapInteger(number),
    (
      skir.ScalarKind_floatWrapper(),
      FormulaTokenKind.integer || FormulaTokenKind.decimal,
    ) =>
      switch (double.tryParse(number)) {
        final value? => skir.DataValue.wrapFloat(value),
        null => null,
      },
    (
      skir.ScalarKind.decimal,
      FormulaTokenKind.integer || FormulaTokenKind.decimal,
    )
        when !number.toLowerCase().contains("e") =>
      skir.DataValue.wrapDecimal(number),
    _ => null,
  };
}
