import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/example_realm_data.dart";
import "package:typewriter_testkit/src/authoring/realm_answers.dart";
import "package:typewriter_testkit/src/authoring/realm_edits.dart";
import "package:typewriter_testkit/src/doubles/realm.dart";

/// Saved content on the definitions of [ExampleRealm].
final class ExampleContent {
  ExampleContent._(String state, {String? review})
    : review = review == null
          ? null
          : skir.PublicationView.serializer.fromBytes(base64Decode(review)),
      document = AuthoringDocument.fromState(
        skir.AuthoringState.serializer.fromBytes(base64Decode(state)),
        catalog: ExampleRealm.catalog,
      );

  final AuthoringDocument document;

  /// Why the Realm cannot publish the content, or null for content nobody asked
  /// it to review.
  final skir.PublicationView? review;

  /// Every resource below the realm root by its type and name, such as
  /// `Book: Market days`, in that order. Two that read the same are numbered.
  late final List<(String, skir.ResourceId)> named = () {
    final counts = <String, int>{};
    return [
      for (final (name, id) in [
        for (final entry in document.entries.values)
          if (entry.id != document.realmRoot) (nameOf(entry.id), entry.id),
      ].sortedBy((it) => it.$1))
        switch (counts[name] = (counts[name] ?? 0) + 1) {
          1 => (name, id),
          final count => ("$name ($count)", id),
        },
    ];
  }();

  /// The type and name of [resource].
  String nameOf(skir.ResourceId resource) {
    final content = document.entry(resource)!.content;
    final catalog = document.catalog;
    final type = catalog.typeDefinitionName(content.configuration.definition);
    final label = catalog.appearanceOf(content).label;
    return label.isEmpty ? type : "$type: $label";
  }
}

/// What a Realm on the real extensions told the panel about its example
/// content, written by the Kotlin definitions themselves (see
/// `services/testing/example-realm`). Change the content there; a definition
/// that changes in Kotlin shows here after `cargo xtask generate panel`.
abstract final class ExampleRealm {
  /// Everything the engine and its extensions publish.
  static final CheckedEditorCatalog catalog = CheckedEditorCatalog(
    skir.EditorCatalog.serializer.fromBytes(base64Decode(exampleRealmCatalog)),
  );

  /// A harbour town someone is building: a little of everything.
  static final ExampleContent content = ExampleContent._(exampleRealmState);

  /// A server a team has built for years: a book of hundreds of pages in
  /// chapters up to eight deep, with pages of 5, 40 and 300 elements, beside two
  /// dozen smaller books. Read when something first asks for it.
  static final ExampleContent large = ExampleContent._(exampleRealmLargeState);

  /// Work that cannot be published yet: a page whose formulas are half written
  /// or read what is not there, beside one that is fine.
  static final ExampleContent troubled = ExampleContent._(
    exampleRealmTroubledState,
    review: exampleRealmTroubledReview,
  );

  /// The saved resources of [content].
  static AuthoringDocument get document => content.document;

  /// The resources of [content] by name, see [ExampleContent.named].
  static List<(String, skir.ResourceId)> get named => content.named;

  /// How the Realm starts a record of each type without type arguments, and of
  /// the others with the arguments [content] chose.
  static final RealmStarts starts = {
    for (final draft in skir.Serializers.iterable(
      skir.PreparationDraft.serializer,
    ).fromBytes(base64Decode(exampleRealmStarts)))
      if ((draft.target, draft.content) case (
        skir.PreparationTarget_recordWrapper(value: final type),
        skir.PreparedContent_recordWrapper(value: final record),
      ))
        type: record.fields.toList(),
  };

  /// What the Realm answered to a panel at work in [document].
  static final RealmAnswers answers = RealmAnswers.fromJson(
    utf8.decode(base64Decode(exampleRealmAnswers)),
    document,
  );

  /// The operations of the catalog, each offered where the Realm offers it.
  static final List<RealmOperation> operations = [
    for (final definition in catalog.snapshot.resourceOperations)
      switch (definition.id.declaration.split(".").last) {
        "Delete" => _operation(
          definition,
          (run) => run.targets.forEach(run.edit.delete),
        ),
        "Duplicate" => _operation(
          definition,
          (run) => run.selection = run.edit.duplicate(run.targets),
        ),
        "LinkWithDuplicate" => _operation(definition, (run) {
          final copies = run.edit.duplicate(run.targets);
          run.edit.linkWith(run.targets, copies.single);
          run.selection = copies;
        }),
        "MoveToOwner" => _operation(
          definition,
          (run) => run.edit.moveTo(
            run.targets,
            run.chosen("destination"),
            anchor: run.anchor("anchor"),
          ),
          destinations: (document, targets) => document.newOwnersOf(targets),
        ),
        "LinkWith" => _operation(
          definition,
          (run) => run.edit.linkWith(run.targets, run.chosen("target")),
          destinations: (document, targets) => document.newLinksOf(targets),
        ),
        "Unlink" => RealmOperation.published(
          definition,
          effect: (run) =>
              run.edit.unlinkFrom(run.targets, run.chosen("target")),
          destinations: (document, targets) => document.linkedWith(targets),
          // It comes and goes with the links someone makes here.
          availability: (document, targets) =>
              document.linkedWith(targets).isEmpty
              ? skir.OperationAvailability.hidden
              : skir.OperationAvailability.enabled,
        ),
        final unknown => throw StateError(
          "The realm double cannot carry out $unknown yet",
        ),
      },
  ];

  static RealmOperation _operation(
    skir.ResourceOperationDefinition definition,
    void Function(RealmOperationRun run) effect, {
    Set<skir.ResourceId> Function(
      AuthoringDocument document,
      List<skir.ResourceId> targets,
    )?
    destinations,
  }) => RealmOperation.published(
    definition,
    effect: effect,
    destinations: destinations,
    availability: (document, targets) {
      final each = [
        for (final target in targets)
          answers.availability(definition.id, document, target),
      ];
      if (each.contains(skir.OperationAvailability.hidden)) {
        return skir.OperationAvailability.hidden;
      }
      return each.firstWhereOrNull(
            (it) => it != skir.OperationAvailability.enabled,
          ) ??
          skir.OperationAvailability.enabled;
    },
  );
}
