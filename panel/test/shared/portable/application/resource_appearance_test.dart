import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Appearances evaluate the displays the real Kotlin catalog assembly
/// published for the framework types.
void main() {
  final catalog = CheckedEditorCatalog(compiledSdkControlCatalog);
  final entry = skir.AuthoringRecord(
    types: const [],
    configuration: selectionOfUse(compiledSdkElementValue.authoredActualType!),
    fields: compiledSdkElementValue.authoredRecord!.fields,
  );

  test("a Book with a blank title is named Book", () {
    final blank = withField(
      compiledSdkBookRecord,
      "title",
      skir.DataValue.wrapStringValue(""),
    );
    final titled = withField(
      compiledSdkBookRecord,
      "title",
      skir.DataValue.wrapStringValue("Main story"),
    );

    expect(catalog.appearanceOf(blank).label, "Book");
    expect(catalog.appearanceOf(titled).label, "Main story");
  });

  test("the most specific declared display names the resource", () {
    final formulas = catalog.displayFormulasFor(entry.configuration);
    final target = formulas?.target;

    expect(target, skir.ResourceMatch.wrapDefinition(_elementDefinition));
    expect(catalog.appearanceOf(entry).label, "Welcome to the village");
  });

  test("parts a display does not override read the type display", () {
    final appearance = catalog.appearanceOf(entry);

    // The element display overrides only the label; accent and icon are the
    // defaults, which read the entry type's own display.
    expect(appearance.accentColor.toARGB32(), 0xFFE74C3C);
    expect(appearance.icon, skir.Icon.wrapIconify("fa6-solid:message"));
  });

  test("a resource without a typed display uses the default display", () {
    final cue = skir.AuthoringRecord(
      types: const [],
      configuration: selectionOfUse(
        skir.NamedTypeUse(definition: _cueDefinition, arguments: const []),
      ),
      fields: const [],
    );

    expect(
      catalog.displayFormulasFor(cue.configuration)?.target,
      skir.ResourceMatch.anyResource,
    );
    expect(catalog.appearanceOf(cue).label, "Cue");
  });

  test("a presentation reads the name for people beside the exact label", () {
    final written = withField(
      compiledSdkBookRecord,
      "title",
      skir.DataValue.wrapStringValue("in_the_harbour"),
    );
    final read = catalog.appearanceOf(written).toExpressionValue();

    expect(read.authoredField("label")?.authoredString, "in_the_harbour");
    expect(read.authoredField("name")?.authoredString, "In the harbour");
    expect(resourceAppearanceFrom(read), catalog.appearanceOf(written));
  });

  test("a missing resource has no appearance", () {
    final document = AuthoredRecords(catalog.snapshot.generation, {
      skir.ResourceId(value: "book"): compiledSdkBookRecord,
    });

    expect(
      resourceAppearanceIn(
        catalog,
        document,
        skir.ResourceId(value: "book"),
      )?.label,
      "Book",
    );
    expect(
      resourceAppearanceIn(
        catalog,
        document,
        skir.ResourceId(value: "removed"),
      ),
      isNull,
    );
  });
}

final _elementDefinition = skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(
    namespace: "kotlin",
    name: "com.typewritermc.elements.Element",
  ),
  revision: 1,
);

final _cueDefinition = skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(
    namespace: "kotlin",
    name: "com.typewritermc.elements.Cue",
  ),
  revision: 1,
);
