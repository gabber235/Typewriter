import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Types that the content of a resource decides, for one an extension could
/// declare: nothing in the panel knows its parameters.
void main() {
  final resource = skir.ResourceId(value: "harbour_scale");
  final weight = derivedType(resource, "Weight");
  final unit = derivedType(resource, "Unit");
  final number = skir.TypeUse.wrapScalar(skir.ScalarKind.decimal);
  final text = skir.TypeUse.wrapScalar(skir.ScalarKind.text);

  ContentTypes said(Map<skir.TypeUse, skir.ContentTypeMeaning> meanings) =>
      ContentTypes(
        meanings: {
          for (final MapEntry(key: type, value: meaning) in meanings.entries)
            (type as skir.TypeUse_namedWrapper).value.definition: meaning,
        },
      );

  CheckedEditorCatalog knowing(ContentTypes types) =>
      ExampleRealm.catalog.withContent(types);

  test("a value of the computed type fits what it stands for, also inside "
      "another type", () {
    final catalog = knowing(
      said({weight: skir.ContentTypeMeaning.wrapSameAs(number)}),
    );
    skir.TypeUse formulaOf(skir.TypeUse type) =>
        skir.TypeUse.wrapNamed(type.varReading(const []));

    expect(catalog.isReadableAs(number, weight), isTrue);
    expect(catalog.isReadableAs(formulaOf(weight), formulaOf(number)), isTrue);
    expect(catalog.isReadableAs(formulaOf(text), formulaOf(weight)), isFalse);
  });

  test("a computed type that may be empty stays so", () {
    final types = said({weight: skir.ContentTypeMeaning.wrapSameAs(number)});

    expect(
      types.follow(skir.TypeUse.createNullable(value: weight)),
      skir.TypeUse.createNullable(value: number),
    );
  });

  test("one that follows another waits for what that one waits for", () {
    final at = authoredFieldLocation(resource, ["scale"]);
    final types = said({
      weight: skir.ContentTypeMeaning.wrapSameAs(unit),
      unit: skir.ContentTypeMeaning.wrapWaitsFor(at),
    });

    expect(
      types.undecided(skir.TypeUse.wrapNamed(weight.varReading(const []))),
      UndecidedType.waitsFor(at),
    );
    expect(types.undecided(number), isNull);
  });

  test("one the Realm has not named yet is still being asked for", () {
    expect(
      const ContentTypes(late: true).undecided(weight),
      const UndecidedType.asking(late: true),
    );
  });

  test("what a resource is called does not tell what it computes", () {
    final document = ExampleRealm.document;
    final catalog = document.catalog;
    for (final (name, id) in ExampleRealm.named) {
      final chosen = document.resource(id)!.configuration;
      expect(
        catalog.typeSelectionName(catalog.heldBy(id, chosen)),
        catalog.typeSelectionName(chosen),
        reason: name,
      );
    }
  });
}
