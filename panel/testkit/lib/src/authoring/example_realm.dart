import "package:archive/archive.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/example_realm_data.dart";
import "package:typewriter_testkit/src/authoring/realm_answers.dart";
import "package:typewriter_testkit/src/authoring/realm_edits.dart";
import "package:typewriter_testkit/src/doubles/realm.dart";

/// The bytes the constant [data] of `example_realm_data.dart` stands for.
Uint8List _embedded(String data) =>
    const GZipDecoder().decodeBytes(base64Decode(data));

/// Saved content on definitions the Kotlin side published.
final class ExampleContent {
  ExampleContent._(String state, CheckedEditorCatalog catalog, {String? review})
    : review = review == null
          ? null
          : skir.PublicationView.serializer.fromBytes(_embedded(review)),
      document = AuthoringDocument.fromState(
        skir.AuthoringState.serializer.fromBytes(_embedded(state)),
        catalog: catalog,
      );

  final AuthoringDocument document;

  /// Why the Realm cannot publish the content, or null for content nobody asked
  /// it to review.
  final skir.PublicationView? review;

  /// Every resource below the realm root by its type and name, such as
  /// `Book: Market days`, in that order. Two that read the same are numbered.
  late final List<(String, skir.ResourceId)> named = namesIn(document);

  /// Every resource of [document] the way [named] names those of the town.
  static List<(String, skir.ResourceId)> namesIn(AuthoringDocument document) {
    final counts = <String, int>{};
    return [
      for (final (name, id) in [
        for (final entry in document.entries.values)
          if (entry.id != document.realmRoot)
            (_nameIn(document, entry.id), entry.id),
      ].sortedBy((it) => it.$1))
        switch (counts[name] = (counts[name] ?? 0) + 1) {
          1 => (name, id),
          final count => ("$name ($count)", id),
        },
    ];
  }

  /// The type and name of [resource].
  String nameOf(skir.ResourceId resource) => _nameIn(document, resource);

  static String _nameIn(AuthoringDocument document, skir.ResourceId resource) {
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
///
/// Everything here is on the [shipped] definitions but [conformance].
abstract final class ExampleRealm {
  /// The engine and the extensions a server gets.
  static final ExampleDefinitions shipped = ExampleDefinitions._(
    catalog: exampleRealmCatalog,
    state: exampleRealmState,
    starts: exampleRealmStarts,
    answers: exampleRealmAnswers,
  );

  /// The [shipped] definitions and those of the conformance extension, whose
  /// types use what no shipped extension uses yet. Its content holds one of each.
  static final ExampleDefinitions conformance = ExampleDefinitions._(
    catalog: exampleRealmConformanceCatalog,
    state: exampleRealmConformanceState,
    starts: exampleRealmConformanceStarts,
    answers: exampleRealmConformanceAnswers,
  );

  /// A harbour town someone is building: a little of everything.
  static ExampleContent get content => shipped.content;

  /// A server a team has built for years: a book of hundreds of pages in
  /// chapters up to eight deep, with pages of 5, 40 and 300 elements, beside two
  /// dozen smaller books. Read when something first asks for it.
  static final ExampleContent large = ExampleContent._(
    exampleRealmLargeState,
    catalog,
  );

  /// One definition of every type of value a creator can hold, as the Realm
  /// starts it, on a page for each letter.
  static final ExampleContent values = ExampleContent._(
    exampleRealmValuesState,
    catalog,
  );

  /// Work that cannot be published yet: a page whose formulas are half written
  /// or read what is not there, beside one that is fine.
  static final ExampleContent troubled = ExampleContent._(
    exampleRealmTroubledState,
    catalog,
    review: exampleRealmTroubledReview,
  );

  static CheckedEditorCatalog get catalog => shipped.catalog;
  static AuthoringDocument get document => content.document;
  static List<(String, skir.ResourceId)> get named => content.named;
  static RealmStarts get starts => shipped.starts;
  static RealmAnswers get answers => shipped.answers;
  static List<RealmOperation> get operations => shipped.operations;
}

/// What a Realm on one set of extensions publishes, holds and answers.
final class ExampleDefinitions {
  ExampleDefinitions._({
    required String catalog,
    required this._state,
    required this._starts,
    required this._answers,
  }) : catalog = CheckedEditorCatalog(
         skir.EditorCatalog.serializer.fromBytes(_embedded(catalog)),
       );

  final String _state;
  final String _starts;
  final String _answers;

  /// Everything the engine and its extensions publish.
  final CheckedEditorCatalog catalog;

  /// What is saved in the Realm.
  late final ExampleContent content = ExampleContent._(_state, catalog);

  /// How the Realm starts everything a creator can make, with each choice of
  /// type arguments it offers.
  late final RealmStarts starts = {
    for (final draft in skir.Serializers.iterable(
      skir.PreparationDraft.serializer,
    ).fromBytes(_embedded(_starts)))
      if (draft.content case skir.PreparedContent_recordWrapper(
        value: final record,
      ))
        record.configuration: record.fields.toList(),
  };

  /// What the Realm answered to a panel at work in [content].
  late final RealmAnswers answers = RealmAnswers.fromJson(
    utf8.decode(_embedded(_answers)),
    content.document,
  );

  /// The operations of the catalog, each offered where the Realm offers it.
  late final List<RealmOperation> operations = [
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
        // It writes a book, its points and a use of it, which only the Realm
        // can. It stands where the Realm offers it and says so.
        "TurnIntoReusableBook" => RealmOperation.published(
          definition,
          effect: (_) {},
          availability: (document, targets) =>
              _offered(definition, document, targets) ==
                  skir.OperationAvailability.hidden
              ? skir.OperationAvailability.hidden
              : skir.OperationAvailability.wrapDisabled(
                  "This needs a real server",
                ),
        ),
        final unknown => throw StateError(
          "The realm double cannot carry out $unknown yet",
        ),
      },
  ];

  RealmOperation _operation(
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
    availability: (document, targets) =>
        _offered(definition, document, targets),
  );

  /// Whether the Realm offered [definition] on each of [targets].
  skir.OperationAvailability _offered(
    skir.ResourceOperationDefinition definition,
    AuthoringDocument document,
    List<skir.ResourceId> targets,
  ) {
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
  }
}
