import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

final _integer = skir.TypeUse.wrapScalar(
  skir.ScalarKind.createInteger(width: skir.IntegerWidth.signedThirtyTwo),
);
final _float = skir.TypeUse.wrapScalar(
  skir.ScalarKind.createFloat(width: skir.FloatWidth.sixtyFour),
);
final _text = skir.TypeUse.wrapScalar(skir.ScalarKind.text);
final _boolean = skir.TypeUse.wrapScalar(skir.ScalarKind.boolean);

void main() {
  test("a plain value becomes the formula that gives it, and comes back", () {
    for (final (value, source, type) in [
      (skir.DataValue.wrapInteger("50"), "50", _integer),
      (skir.DataValue.wrapInteger("-3"), "-3", _integer),
      (skir.DataValue.wrapFloat(12.5), "12.5", _float),
      (skir.DataValue.wrapFloat(45), "45", _float),
      (skir.DataValue.wrapBoolean(true), "true", _boolean),
      (skir.DataValue.wrapStringValue(""), '""', _text),
      (
        skir.DataValue.wrapStringValue(r'Say "hi" for $5 \ now'),
        r'"Say \"hi\" for \$5 \\ now"',
        _text,
      ),
      (
        skir.DataValue.wrapStringValue("One\nTwo\r\n\tThree"),
        r'"One\nTwo\r\n\tThree"',
        _text,
      ),
    ]) {
      expect(formulaGiving(value), source);
      expect(valueGivenBy(source, type), value, reason: source);
    }
  });

  test("what has to be worked out, or gives another type, is no value", () {
    for (final (source, type) in [
      ("50 * 2", _integer),
      ("coins", _integer),
      ("1.5", _integer),
      ('"50"', _integer),
      (r'"You carry ${coins}"', _text),
      ("50", _text),
      ('"open', _text),
      ("-true", _boolean),
      ("", _integer),
      ("5 // base damage", _integer),
      ("/* base damage */ 5", _integer),
    ]) {
      expect(valueGivenBy(source, type), isNull, reason: source);
    }
    expect(formulaGiving(skir.DataValue.unfilled), isNull);
  });
}
