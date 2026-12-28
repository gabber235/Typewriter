import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/example_realm_data.dart";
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

  /// The operations of the catalog the double can carry out. The others need
  /// the Realm's own planning.
  static final List<RealmOperation> operations = [
    for (final definition in catalog.snapshot.resourceOperations)
      if (definition.id.declaration == "com.typewritermc.operations.Delete")
        RealmOperation.published(
          definition,
          effect: (edit, targets) => targets.forEach(edit.delete),
          hiddenOn: _isSection,
        )
      else if (definition.id.declaration ==
          "com.typewritermc.operations.Duplicate")
        RealmOperation.published(
          definition,
          effect: (edit, targets) => targets.forEach(edit.copy),
          // Copying what a resource owns takes the planning of the Realm.
          hiddenOn: (document, resource) =>
              _isSection(document, resource) ||
              document.ownedBy(resource).isNotEmpty,
        ),
  ];

  /// Whether [resource] is the realm root or a section it owns, which the Realm
  /// always keeps.
  static bool _isSection(
    AuthoringDocument document,
    skir.ResourceId resource,
  ) => document.relations.ownerPath(resource).owners.length <= 1;
}

extension on AuthoringEdit {
  /// Another resource with everything in [original], beside it in its owner.
  void copy(skir.ResourceId original) {
    final id = skir.ResourceId(value: const Uuid().v4());
    create(id, resource(original)!);
    final owner = toDocument().relations.ownerPath(original).owners.first;
    final link = links.firstWhere(
      (link) =>
          {link.first, link.second}.containsAll([original, owner]) &&
          link.first != link.second,
    );
    final relation = ExampleRealm.catalog.snapshot.relations.firstWhere(
      (relation) => relation.id == link.contract,
    );
    final first = link.first == owner;
    final among = (first ? link.firstLocation : link.secondLocation)!;
    final place = skir.ValueLocation(
      resource: owner,
      path: skir.ValuePath(
        segments: [
          ...among.segments.take(among.segments.length - 1),
          skir.PathSegment.createItem(
            id: skir.ItemId(value: "item:${id.value}"),
          ),
        ],
      ),
    );
    connect(
      skir.LinkOccurrence(
        id: skir.LinkOccurrenceId(
          endpoint: first ? relation.first.id : relation.second.id,
          location: place,
        ),
        source: owner,
        target: skir.LinkTarget(resource: id, opposite: null),
      ),
      id,
    );
  }
}
