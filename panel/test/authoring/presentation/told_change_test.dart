import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

FieldDifference _said(List<String> names, String before, String after) =>
    FieldDifference(
      path: skir.ValuePath(segments: const []),
      names: names,
      before: skir.DataValue.wrapStringValue(before),
      after: skir.DataValue.wrapStringValue(after),
    );

void main() {
  final document = realmDocument();
  List<ToldPart> parts(List<FieldDifference> differences) => toldParts(
    differences,
    document,
    document.resources.values.first.configuration,
  );

  test("what is in the resource itself comes before its parts", () {
    final told = parts([
      _said(["Position", "X"], "118", "120"),
      _said(["Typing Speed"], "40", "30"),
      _said(["Position", "Z"], "-240", "-242"),
    ]);

    expect(told.map((it) => it.name), [null, "Position"]);
    expect(told.first.values.single.name, "Typing speed");
    expect(told.last.values.map((it) => it.name), ["X", "Z"]);
  });

  test("a text of more than a few words does not share a line", () {
    final part = parts([
      _said(["Name"], "Tobin", "Old Tobin"),
      _said(["Text"], "Hello", "Hello, and welcome to the harbour of the town"),
      _said(["Note"], "One", "One\nTwo"),
    ]).single;

    expect(part.values.map((it) => it.name), ["Name"]);
    expect(part.texts.map((it) => it.name), ["Text", "Note"]);
  });

  test("a list of hundreds of values is told in more than one part", () {
    final told = parts([
      for (var at = 0; at < 500; at++) _said(["Line $at"], "No", "Yes"),
    ]);

    expect(told.length, greaterThan(20));
    expect(told.map((it) => it.length).sum, 500);
  });
}
