import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Runs the shared recursive Var fixture
/// (`skir-src/editor/v1/fixtures/recursive_var_conformance.json`, format in
/// `operations/README.md` there) through
/// [PortableValueAdmission.inspectPortableValue].
void main() {
  final document = jsonDecode(
    File("../skir-src/editor/v1/fixtures/recursive_var_conformance.json")
        .readAsStringSync(),
  ) as Map<String, Object?>;
  final type = skir.TypeUse.serializer.fromJson(document["type"]);
  final catalog = authoredCatalog([
    for (final definition in document["typeDefinitions"]! as List<Object?>)
      declaredDefinition(skir.TypeDefinition.serializer.fromJson(definition)),
  ]);
  final ids = <String>{};

  for (final fixture
      in (document["cases"]! as List<Object?>).cast<Map<String, Object?>>()) {
    final id = fixture["id"]! as String;
    final unique = ids.add(id);
    test("$id is judged as the Realm judges it", () {
      expect(unique, isTrue, reason: "case ids are unique");
      expectFixtureKeys(fixture, {"id", "value", "problems"}, "case");
      final inspection = catalog.inspectPortableValue(
        type,
        fixtureValue(fixture["value"]! as Map<String, Object?>),
      );
      expect([
        for (final problem in inspection.structuralProblems)
          fixtureLocation(
            skir.ValueLocation(
              resource: skir.ResourceId(value: "holder"),
              path: problem.path,
            ),
          ),
      ], fixture["problems"]);
    });
  }
}
