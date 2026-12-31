import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/drawn_fields.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/explorer/catalog_lines.dart";

void main() {
  for (final (name, definitions, published) in [
    ("a server", ExampleRealm.shipped, PublishedCatalog.shipped),
    ("conformance", ExampleRealm.conformance, PublishedCatalog.conformance),
  ]) {
    group("the catalog of $name", () {
      final catalog = definitions.catalog.snapshot;

      test("has a part for every type and presentation it publishes", () {
        expect([
          for (final part in published.parts)
            if (part is PublishedTypePart) part.type!.definition.id,
        ], unorderedEquals([for (final it in catalog.types) it.definition.id]));
        expect([
          for (final part in published.parts)
            if (part is PublishedLook) part.material,
        ], unorderedEquals(catalog.presentationMaterials));
        expect(
          {
            for (final part in published.parts)
              if (part is PublishedLook) part.material.provider,
          },
          {for (final it in catalog.presentations) it.id},
          reason: "a presentation without a layout is missing",
        );
        expect({
          for (final part in published.parts) part.key,
        }, hasLength(published.parts.length));
      });

      test("shows each part in the example content or says why not", () {
        final silent = <String>[];
        for (final part in published.parts) {
          final said = switch (part.example) {
            ShownPart(:final location) =>
              published.document.resource(location.resource) != null,
            MadePart(:final type) =>
              definitions.catalog.creatableTypes.contains(type.definition),
            UnseenPart(:final reason) => reason.isNotEmpty,
          };
          if (!said) silent.add("${part.source.name}: ${part.name}");
        }
        expect(silent.join("\n"), isEmpty);
      });

      test("calls no two parts in one folder the same, and tells something "
          "about each", () {
        final known = <String>{};
        final same = [
          for (final part in published.parts)
            if (!known.add(
              [...?CatalogOrder.source.foldersOf(part), part.name].join(" / "),
            ))
              "${part.source.name}: ${part.name}",
        ];
        expect(same.join("\n"), isEmpty);
        expect([
          for (final part in published.parts)
            if (part.about.trim().isEmpty) part.name,
        ], isEmpty);
      });

      test("shows a value only in a field its form draws", () {
        final drawn = DrawnFields(definitions.catalog);
        for (final part in published.parts) {
          for (final location in [
            if (part.example case ShownPart(:final location)) location,
            ?part.start,
          ]) {
            if (location.path.segments.firstOrNull
                case skir.PathSegment_fieldWrapper(:final value)) {
              expect(
                drawn.of(
                  published.document.resource(location.resource)!.configuration,
                ),
                contains(value.name),
                reason: part.name,
              );
            }
          }
        }
      });

      test("shows a page that holds something, or says why it is empty", () {
        for (final part in published.parts.whereType<PublishedLook>()) {
          if (part.role != skir.PresentationRole.workspace) continue;
          if (part.example case ShownPart(:final location)) {
            final document = published.document;
            final type = document.resource(location.resource)!.configuration;
            if (definitions.catalog.owningFields(type).isEmpty) continue;
            expect(
              document.relations.ownedBy(location.resource).isNotEmpty ||
                  part.about.contains(RegExp("nothing on it|stays empty")),
              isTrue,
              reason: part.name,
            );
          }
        }
      });

      test("shows a presentation only where the panel really picks it", () {
        for (final part in published.parts.whereType<PublishedLook>()) {
          if (part.example case ShownPart(:final location)
              when location.path.segments.isEmpty) {
            final record = published.document.resource(location.resource)!;
            expect(
              definitions.catalog.selectPresentation(
                record.configuration,
                part.role,
              ),
              isA<SelectedEditorPresentation>().having(
                (it) => it.material,
                "material",
                part.material,
              ),
              reason: part.name,
            );
          }
        }
      });

      test("has the example content whole", () {
        final document = published.document;
        final books = definitions.catalog.snapshot.types.firstWhere(
          (it) => it.searchKey == "book",
        );
        expect(document.realmRoot, isNotNull, reason: "one Realm, one root");
        expect(
          document
              .instancesOf(books.definition.id)
              .map(document.relations.ownerOf)
              .toSet(),
          hasLength(1),
          reason: "every book is in the one library",
        );
        expect(document.relations.problems, isEmpty);
        expect(published.document.relations.resourceProblems, isEmpty);
      });
    });
  }

  test(
    "offers to make a type that no content has, where something holds it",
    () {
      // Its content holds only the types of the conformance extension.
      final published = PublishedCatalog.of(ExampleRealm.conformance);
      final document = published.document;
      final catalog = document.catalog;
      final made = [
        for (final part in published.parts.whereType<PublishedTypePart>())
          if (part.example case MadePart(:final type)) (part, type),
      ];

      expect(made, isNotEmpty);
      for (final (part, type) in made) {
        final wanted = part.type!.definition.id;
        expect(catalog.creatableTypes, contains(type.definition));
        expect(document.placeForNew(type), isNotNull, reason: part.name);
        expect(
          catalog.isNominalSubtype(type.definition, wanted),
          isTrue,
          reason: "making it shows ${part.name}",
        );
        expect(
          document.entries.values.where(
            (it) => catalog.isNominalSubtype(
              it.content.configuration.definition,
              wanted,
            ),
          ),
          isEmpty,
          reason: "${part.name} is already in the content",
        );
      }

      final action = published.parts.whereType<PublishedTypePart>().firstWhere(
        (it) => it.name == "Simple Message Action",
      );
      expect(
        action.example,
        isA<UnseenPart>().having(
          (it) => it.reason,
          "reason",
          contains("nothing in the example content can hold it"),
        ),
        reason: "this content has no page for an action",
      );
    },
  );

  test("shows the page of a section, and says of one without a page that the "
      "sidebar leaves it out", () {
    PartExample typeOf(PublishedCatalog published, String name) => published
        .parts
        .whereType<PublishedTypePart>()
        .firstWhere((it) => it.name == name)
        .example;
    final internal = isA<UnseenPart>().having(
      (it) => it.reason,
      "reason",
      allOf(contains("has no page"), contains("sidebar leaves it out")),
    );

    expect(typeOf(PublishedCatalog.shipped, "Game"), internal);
    final conformance = PublishedCatalog.conformance;
    expect(typeOf(conformance, "Synthetic Store"), internal);
    expect(typeOf(conformance, "Synthetic Board"), isA<ShownPart>());
  });

  test("shows how a picker draws something only where a form can pick it", () {
    final published = PublishedCatalog.shipped;
    final pickers = published.parts.whereType<PublishedLook>().where(
      (it) => it.role == skir.PresentationRole.referencePickerResult,
    );

    for (final picker in pickers) {
      switch (picker.example) {
        case ShownPart(:final location):
          expect(
            published.linkTo(location.resource),
            isNotNull,
            reason: "nothing leads to the example of ${picker.name}",
          );
        case UnseenPart(:final reason):
          expect(reason, isNotEmpty);
        case MadePart():
      }
    }
    expect(pickers.map((it) => it.example), contains(isA<ShownPart>()));
  });

  test("finds what is called so before what only mentions it", () {
    final found = catalogLines(
      PublishedCatalog.shipped.parts,
      order: CatalogOrder.source,
      open: const {},
      words: "book",
    ).whereType<CatalogPartLine>();

    expect(found.first.part.name, "Book");
    expect(
      found.any((it) => !it.part.name.toLowerCase().contains("book")),
      isTrue,
      reason: "what mentions it is still there",
    );
  });

  test("knows a page and its layout from the engine core, not from the engine "
      "it arrives in", () {
    final sequence = PublishedCatalog.shipped.parts.where(
      (it) => it.name == "Sequence" && it.source.name == "engine-core",
    );

    expect(
      sequence.whereType<PublishedLook>().map((it) => it.role),
      contains(skir.PresentationRole.workspace),
    );
    expect(sequence.whereType<PublishedTypePart>(), isNotEmpty);
  });
}
