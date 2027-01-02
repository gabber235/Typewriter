import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What the realm shares with its content, as a Realm double keeps it while
/// someone works: each answer starts from what the Realm said about the saved
/// content, with the values that were set or taken away since.
///
/// A configuration for one owner that was made since counts before everything
/// the Realm named, nearest owner first. Order among shared ones is the Realm's
/// own to prove.
extension ConfigurationDouble on AuthoringDocument {
  /// The [recorded] sections about [subject] as they are in this document.
  List<skir.InspectorSection> currentConfigurations(
    skir.ResourceId subject,
    List<skir.InspectorSection> recorded,
  ) => [
    for (final section in recorded)
      section.writer == skir.InspectorWriter.configuration
          ? _current(subject, section)
          : section,
  ];

  skir.InspectorSection _current(
    skir.ResourceId subject,
    skir.InspectorSection section,
  ) {
    final style = skir.TypeUse.wrapNamed(section.id.subjectType);
    final owned = [
      for (final owner in [subject, ...relations.ownerPath(subject).owners])
        ?_managedFor(owner, style),
    ];
    final recorded = section.sources.where((source) => entry(source) != null);
    final sources = {...owned, ...recorded}.toList();
    final local = section.local == subject
        ? subject
        : _managedFor(subject, style);
    return skir.InspectorSection(
      id: section.id,
      writer: section.writer,
      sources: sources,
      local: local,
      fields: [
        for (final field in section.fields)
          _currentField(field, sources: sources, local: local),
      ],
    );
  }

  skir.InspectorField _currentField(
    skir.InspectorField field, {
    required List<skir.ResourceId> sources,
    required skir.ResourceId? local,
  }) {
    final layers = [
      for (final source in sources)
        if (skir.ValueLocation(
              resource: source,
              path: editorRootPath.field("values").followedBy(field.path),
            )
            case final at)
          if (read(at) case PortablePathValue(:final value))
            skir.InspectorLayer(
              at: at,
              value: value,
              during: null,
              book: null,
              owner: resource(source)?.managedTarget,
            ),
      ...field.layers.where((layer) => layer.at == null),
    ];
    final first = layers.firstOrNull;
    return skir.InspectorField(
      path: field.path,
      type: field.type,
      expandable: field.expandable,
      layers: layers,
      canPin:
          first != null &&
          (local == null || first.at?.resource != local) &&
          first.value.authoredActualType != skir.formulaUse,
    );
  }

  /// The configuration of [style] that belongs to [owner] alone.
  skir.ResourceId? _managedFor(skir.ResourceId owner, skir.TypeUse style) =>
      entries.values
          .where(
            (entry) =>
                entry.content.managedTarget == owner &&
                entry.content.configuration.chosenAt(0) == style,
          )
          .firstOrNull
          ?.id;
}

extension ConfigurationEdits on AuthoringEdit {
  /// Makes [change] to what the realm shares with [subject].
  void changeConfiguration(
    skir.ResourceId subject,
    skir.AuthoringAction_Configuration change,
  ) {
    final document = toDocument();
    final style = skir.TypeUse.wrapNamed(change.style);
    final own = document.resource(subject)?.configuration.chosenAt(0) == style
        ? subject
        : document._managedFor(subject, style);
    skir.ValueLocation at(skir.ResourceId set) => skir.ValueLocation(
      resource: set,
      path: editorRootPath.field("values").followedBy(change.field),
    );
    switch (change.change) {
      case skir.ConfigurationChange_pinWrapper(:final value):
      case skir.ConfigurationChange_setWrapper(:final value):
        set(at(own ?? _manage(subject, style)), value);
      case skir.ConfigurationChange.unset:
        if (own == null) return;
        unset(at(own));
        // One for a single owner goes with the last value it sets.
        final values = toDocument().resource(own)?.authoredField("values");
        final sets = switch (values?.authoredPayload) {
          skir.DataValue_recordWrapper(:final value) => value.fields.length,
          _ => 0,
        };
        if (own != subject && sets == 0) this.delete(own);
      case skir.ConfigurationChange.remove:
        if (own != null) this.delete(own);
        for (final MapEntry(key: id, value: entry)
            in document.entries.entries) {
          final record = entry.content;
          final targets = record.chosenTargets;
          if (record.configuration.chosenAt(0) != style) continue;
          if (!targets.contains(subject)) continue;
          if (targets.every((it) => it == subject)) {
            this.delete(id);
            continue;
          }
          final chosen = editorRootPath.field("scope").field("targets");
          for (final item
              in record
                  .authoredField("scope")!
                  .authoredField("targets")!
                  .authoredItems!) {
            if (item.value.authoredLink?.target.resource != subject) continue;
            remove(skir.ValueLocation(resource: id, path: chosen), item.id);
          }
        }
      default:
        throw StateError("The Realm double makes no shared configurations");
    }
  }

  /// A new configuration for [owner] alone, shaped like one the content has.
  skir.ResourceId _manage(skir.ResourceId owner, skir.TypeUse style) {
    final document = toDocument();
    final example = document.entries.values.firstWhere(
      (entry) => entry.content.managedTarget != null,
      orElse: () => throw StateError(
        "The content of this Realm double has no configuration for one owner",
      ),
    );
    final id = skir.ResourceId(value: const Uuid().v4());
    final section = document.relations.ownerOf(example.id)!;
    final sets = skir.ValueLocation(
      resource: section,
      path: editorRootPath.field("sets"),
    );
    final held = switch (document.read(sets)) {
      PortablePathValue(:final value) => value.authoredItems!.first.value,
      _ => throw StateError("The configurations of $section are missing"),
    };
    final link = skir.DataValue.createLink(
      endpoint: held.authoredLink!.endpoint,
      target: skir.LinkTarget(resource: id, opposite: null, inlet: null),
    );
    final old = example.content.configuration.chosenAt(0)!;
    final record = skir.AuthoringRecord.serializer;
    final use = skir.TypeUse.serializer;
    final resource = skir.ResourceId.serializer;
    final copy = record.fromJsonCode(
      record
          .toJsonCode(example.content)
          .replaceAll(use.toJsonCode(old), use.toJsonCode(style))
          .replaceAll(
            resource.toJsonCode(example.content.managedTarget!),
            resource.toJsonCode(owner),
          ),
    );
    create(
      id,
      (copy.toMutable()
            ..fields = [
              for (final field in copy.fields)
                if (field.name != "section")
                  skir.FieldValue(
                    name: field.name,
                    value: field.name == "values"
                        ? skir.DataValue.createNamed(
                            actualType: field.value.authoredActualType!,
                            payload: skir.DataValue.createRecord(
                              fields: const [],
                            ),
                          )
                        : field.value,
                  ),
            ])
          .toFrozen(),
    );
    insert(
      sets,
      null,
      skir.ListItem(
        id: skir.ItemId(value: const Uuid().v4()),
        value: switch (held.authoredActualType) {
          final type? => skir.DataValue.createNamed(
            actualType: type,
            payload: link,
          ),
          null => link,
        },
      ),
    );
    return id;
  }
}
