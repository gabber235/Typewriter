import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final catalog = libraryCatalog();

  test("creatable types exclude the realm root and its sections", () {
    expect(catalog.creatableTypes.toSet(), {
      libraryType("book"),
      libraryType("page"),
      libraryType("tag"),
      libraryType("track"),
      libraryType("viewTrack"),
      libraryType("personTrack"),
      libraryType("wordsTrack"),
      libraryType("lightTrack"),
      libraryType("soundTrack"),
      libraryType("cue"),
      libraryType("viewCue"),
      libraryType("personCue"),
      libraryType("wordsCue"),
      libraryType("lightCue"),
      libraryType("soundCue"),
    });
    expect(
      catalog.isRealmRoot(catalog.beginSelection(libraryType("realm"))),
      isTrue,
    );
    expect(
      catalog.isRealmSection(catalog.beginSelection(libraryType("library"))),
      isTrue,
    );
    expect(
      catalog.isRealmSection(catalog.beginSelection(libraryType("taxonomy"))),
      isTrue,
    );
    expect(
      catalog.isRealmSection(catalog.beginSelection(libraryType("scene"))),
      isTrue,
    );
    expect(
      catalog.isRealmSection(catalog.beginSelection(libraryType("book"))),
      isFalse,
    );
  });

  test("a value of the game is not creatable, as the realm creates it", () {
    final withGame = CheckedEditorCatalog(
      (catalog.snapshot.toMutable()..gameValue = libraryType("cue")).toFrozen(),
    );
    expect(withGame.creatableTypes, isNot(contains(libraryType("cue"))));
    expect(withGame.creatableTypes, contains(libraryType("track")));
  });

  test("creation templates are keyed by creatable types", () {
    expect(
      catalog.resourceCreationTemplate(libraryType("book")),
      ResourceCreationTemplate(
        type: libraryType("book"),
        configuration: catalog.beginSelection(libraryType("book")),
      ),
    );
    expect(catalog.resourceCreationTemplate(libraryType("library")), isNull);
    expect(catalog.resourceCreationTemplate(libraryType("realm")), isNull);
  });

  test("a type with open arguments is not offered as a plain creation", () {
    final book = libraryType("book");
    expect(catalog.createsWithoutTypeArguments(book), isTrue);
    final generic = CheckedEditorCatalog(
      (catalog.snapshot.toMutable()
            ..types = [
              for (final type in catalog.snapshot.types)
                if (type.definition.id == book)
                  (type.toMutable()
                        ..definition =
                            (type.definition.toMutable()
                                  ..parameters = [
                                    skir.TypeParameter(
                                      key: skir.ParameterKey(
                                        owner: book,
                                        index: 0,
                                      ),
                                      name: "T",
                                      bounds: const [],
                                      derived: false,
                                    ),
                                  ])
                                .toFrozen())
                      .toFrozen()
                else
                  type,
            ])
          .toFrozen(),
    );
    expect(generic.resourceCreationTemplate(book), isNotNull);
    expect(generic.createsWithoutTypeArguments(book), isFalse);
  });

  test(
    "owning fields name the link fields a resource owns members through",
    () {
      final pages = catalog
          .owningFields(catalog.beginSelection(libraryType("book")))
          .single;
      expect(pages.field, "pages");
      expect(pages.memberType, libraryType("page"));
      expect(pages.ownership.member.id.value, "$bookPagesRelation:second");
      expect(
        catalog.owningFieldAt(
          catalog.beginSelection(libraryType("book")),
          editorRootPath.field("pages"),
        ),
        pages,
      );
      expect(
        catalog.owningFieldAt(
          catalog.beginSelection(libraryType("book")),
          editorRootPath.field("tags"),
        ),
        isNull,
      );
      expect(
        catalog.owningFields(catalog.beginSelection(libraryType("tag"))),
        isEmpty,
      );
    },
  );

  test("declared presentations ignore role fallbacks", () {
    expect(
      catalog.declaresPresentation(
        catalog.beginSelection(libraryType("page")),
        skir.PresentationRole.workspace,
      ),
      isTrue,
    );
    expect(
      catalog.declaresPresentation(
        catalog.beginSelection(libraryType("book")),
        skir.PresentationRole.workspace,
      ),
      isFalse,
    );
    expect(
      catalog.declaresPresentation(
        catalog.beginSelection(libraryType("book")),
        skir.PresentationRole.navigator,
      ),
      isTrue,
    );
  });

  test("the kinds of a closed type come as Kotlin declares them, those of an "
      "open type by name", () {
    final catalog = ExampleRealm.catalog;
    List<String> kinds(String named) {
      final type = catalog.snapshot.types.singleWhere(
        (type) =>
            catalog.hasKinds(type.definition.id) &&
            catalog.typeDefinitionName(type.definition.id) == named,
      );
      return [
        for (final kind in catalog.kindsOf(
          skir.NamedTypeUse(
            definition: type.definition.id,
            arguments: const [],
          ),
        ))
          catalog.typeDefinitionName(kind.definition),
      ];
    }

    expect(kinds("Reuse"), ["Runs once", "Reusable"]);
    expect(kinds("Configuration scope"), [
      "Everywhere",
      "Chosen content",
      "One owner",
    ]);
    expect(kinds("Tick subscription"), ["Every tick", "Interval Event"]);
  });

  for (final (name, definitions) in [
    ("shipped", ExampleRealm.shipped),
    ("conformance", ExampleRealm.conformance),
  ]) {
    test("a choice between $name kinds leaves none out", () {
      final catalog = definitions.catalog;
      bool isAbstract(skir.PublishedType type) =>
          !type.definition.representation.isInstantiable;
      final missing = {
        for (final type in catalog.snapshot.types)
          if (catalog.hasKinds(type.definition.id) &&
              type.definition.parameters.isEmpty)
            catalog.typeDefinitionName(type.definition.id):
                {
                      for (final kind in catalog.snapshot.types)
                        if (kind.status == skir.DeclarationStatus.ready &&
                            !isAbstract(kind) &&
                            kind.ancestorTemplates.any(
                              (it) => it.definition == type.definition.id,
                            ))
                          kind.definition.id,
                    }
                    .difference({
                      for (final offered in catalog.kindsOf(
                        skir.NamedTypeUse(
                          definition: type.definition.id,
                          arguments: const [],
                        ),
                      ))
                        offered.definition,
                    })
                    .map(catalog.typeDefinitionName)
                    .toSet(),
      };

      expect(missing, isNotEmpty);
      missing.removeWhere((_, kinds) => kinds.isEmpty);
      expect(missing, isEmpty);
    });
  }

  test("the kinds of a value keep the type arguments its field chose", () {
    final shipped = ExampleRealm.shipped.catalog;
    final values = {
      for (final type in shipped.creatableTypes)
        for (final configuration in [
          for (final choice in shipped.creationChoices(type))
            choice.configuration,
        ])
          for (final field in shipped.fieldNames(configuration))
            if (shipped.valueTypeAt(configuration, editorRootPath.field(field))
                case skir.TypeUse_namedWrapper(:final value)
                when value.arguments.isNotEmpty &&
                    shipped.hasKinds(value.definition))
              value,
    };

    expect(values, isNotEmpty);
    for (final value in values) {
      final expected = skir.TypeUse.wrapNamed(value);
      for (final kind in shipped.concreteRecordSelections(
        selectionOfUse(value),
      )) {
        final complete = shipped.completeUse(kind);
        expect(complete, isNotNull, reason: shipped.typeSelectionName(kind));
        expect(
          shipped.isReadableAs(skir.TypeUse.wrapNamed(complete!), expected),
          isTrue,
          reason: shipped.typeSelectionName(kind),
        );
      }
    }
  });
}

extension on CheckedEditorCatalog {
  Iterable<String> fieldNames(skir.TypeSelection type) =>
      switch (this.selected(type)?.definition.representation) {
        skir.RepresentationTemplate_recordWrapper(:final value) =>
          value.fields.map((field) => field.owner.name),
        _ => const [],
      };
}
