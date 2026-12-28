import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/example_realm_data.dart";
import "package:typewriter_testkit/src/authoring/realm_answers.dart";
import "package:typewriter_testkit/src/authoring/realm_edits.dart";
import "package:typewriter_testkit/src/doubles/realm.dart";

/// What a Realm on the real extensions told the panel about its example
/// content, written by the Kotlin definitions themselves (see
/// `services/testing/example-realm`). Change the content there; a definition
/// that changes in Kotlin shows here after `cargo xtask generate panel`.
abstract final class ExampleRealm {
  /// Everything the engine and its extensions publish.
  static final CheckedEditorCatalog catalog = CheckedEditorCatalog(
    skir.EditorCatalog.serializer.fromBytes(base64Decode(exampleRealmCatalog)),
  );

  /// The saved content.
  static final AuthoringDocument document = AuthoringDocument.fromState(
    skir.AuthoringState.serializer.fromBytes(base64Decode(exampleRealmState)),
    catalog: catalog,
  );

  /// Every resource below the realm root by its type and name, such as
  /// `Book: Market days`, in that order. Two that read the same are numbered.
  static final List<(String, skir.ResourceId)> named = () {
    final counts = <String, int>{};
    return [
      for (final (name, id) in [
        for (final entry in document.entries.values)
          if (entry.id != document.realmRoot) (_nameOf(entry), entry.id),
      ].sortedBy((it) => it.$1))
        switch (counts[name] = (counts[name] ?? 0) + 1) {
          1 => (name, id),
          final count => ("$name ($count)", id),
        },
    ];
  }();

  /// How [resource] reads in [named].
  static String nameOf(skir.ResourceId resource) =>
      _nameOf(document.entry(resource)!);

  static String _nameOf(skir.AuthoringResource resource) {
    final content = resource.content;
    final type = catalog.typeDefinitionName(content.configuration.definition);
    final label = catalog.appearanceOf(content).label;
    return label.isEmpty ? type : "$type: $label";
  }

  /// How the Realm starts a record of each type that needs no choice of type
  /// arguments first.
  static final RealmStarts starts = {
    for (final draft in skir.Serializers.iterable(
      skir.PreparationDraft.serializer,
    ).fromBytes(base64Decode(exampleRealmStarts)))
      if ((draft.target, draft.content) case (
        skir.PreparationTarget_recordWrapper(value: final type),
        skir.PreparedContent_recordWrapper(value: final record),
      ))
        type.definition: record.fields.toList(),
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
