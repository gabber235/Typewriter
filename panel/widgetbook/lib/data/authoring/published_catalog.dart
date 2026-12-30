import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// Everything a Realm publishes, each part with the place that shows it or the
/// reason nothing does.
///
/// It is read from the generated catalog and the example content alone. What
/// Kotlin adds, renames or takes away shows here after the next
/// `cargo xtask generate panel`, without a change in Dart.
final class PublishedCatalog {
  /// Reads [definitions] over their own content and [others], whose types are
  /// all among the published ones. [values] holds a value of every kind the way
  /// the Realm starts it.
  factory PublishedCatalog.of(
    ExampleDefinitions definitions, {
    Iterable<ExampleContent> others = const [],
    ExampleContent? values,
  }) {
    final contents = [
      definitions.content.document,
      for (final other in others) other.document,
    ];
    final written = {for (final it in contents) ...it.entries.keys};
    final document = [...contents, ?values?.document].reduce(_together);
    final places = _Places(document);
    final starts = values == null
        ? null
        : _Places(
            document,
            only: values.document.entries.keys.toSet().difference(written),
          );
    final catalog = definitions.catalog;
    return PublishedCatalog._(document, [
      for (final material in catalog.snapshot.presentationMaterials)
        places.look(material, definitions.sources, starts),
      for (final type in catalog.snapshot.types)
        places.type(type, definitions.sources, starts),
    ]);
  }

  const PublishedCatalog._(this.document, this.parts);

  /// The engine and the extensions a server gets, over the example town and one
  /// definition of every kind of value.
  static final shipped = PublishedCatalog.of(
    ExampleRealm.shipped,
    values: ExampleRealm.values,
  );

  /// The same with the conformance extension and its own content.
  static final conformance = PublishedCatalog.of(
    ExampleRealm.conformance,
    others: [ExampleRealm.content],
    values: ExampleRealm.values,
  );

  /// Where every example is.
  final AuthoringDocument document;

  /// Every presentation and then every type, in the order of the catalog.
  final List<PublishedPart> parts;

  /// [one] with everything below the sections of [other], in its own sections.
  /// It knows every type of [other].
  static AuthoringDocument _together(
    AuthoringDocument one,
    AuthoringDocument other,
  ) {
    // Every Realm made its own root and sections, so those of one stand in for
    // those of the other.
    final root = other.realmRoot;
    final shared = {
      for (final id in [?root, ...?other.relations.children[root]])
        id: ?one
            .instancesOf(other.resource(id)!.configuration.definition)
            .firstOrNull,
    };
    T moved<T>(skir.Serializer<T> serializer, T part) {
      var written = serializer.toJsonCode(part);
      for (final MapEntry(key: from, value: to) in shared.entries) {
        written = written.replaceAll('"${from.value}"', '"${to.value}"');
      }
      return serializer.fromJsonCode(written);
    }

    final linked = {
      for (final link in other.links)
        if (shared.containsKey(link.first))
          link.second
        else if (shared.containsKey(link.second))
          link.first,
    };
    final sections = {
      for (final MapEntry(key: from, value: to) in shared.entries)
        to: _holdingBoth(
          one.entry(to)!,
          moved(skir.AuthoringResource.serializer, other.entry(from)!),
        ),
    };
    return one.copyWith(
      entries: Map.unmodifiable({
        ...one.entries,
        ...sections,
        for (final MapEntry(key: id, value: entry) in other.entries.entries)
          if (!shared.containsKey(id))
            id: linked.contains(id)
                ? moved(skir.AuthoringResource.serializer, entry)
                : entry,
      }),
      links: List.unmodifiable([
        ...one.links,
        for (final link in other.links)
          if (!shared.containsKey(link.first) &&
              !shared.containsKey(link.second))
            link
          else if (!shared.containsKey(link.first) ||
              !shared.containsKey(link.second))
            moved(skir.LinkProjection.serializer, link),
      ]),
    );
  }

  /// [section] whose lists also link to what those of [other] link to.
  static skir.AuthoringResource _holdingBoth(
    skir.AuthoringResource section,
    skir.AuthoringResource other,
  ) {
    skir.ResourceId? target(skir.ListItem item) =>
        item.value.authoredLink?.target.resource;
    skir.DataValue both(skir.FieldValue field) {
      final theirs = other.content.fields
          .where((it) => it.name == field.name)
          .firstOrNull;
      final payload = field.value.authoredPayload;
      if (payload is! skir.DataValue_listValueWrapper) return field.value;
      final own = payload.value.items;
      final known = {for (final item in own) target(item)};
      return field.value.withAuthoredPayload(
        skir.DataValue.createListValue(
          items: [
            ...own,
            for (final item
                in theirs?.value.authoredItems ?? const <skir.ListItem>[])
              if (target(item) case final id? when !known.contains(id)) item,
          ],
        ),
      );
    }

    return skir.AuthoringResource(
      id: section.id,
      content: skir.AuthoringRecord(
        types: section.content.types,
        configuration: section.content.configuration,
        fields: [
          for (final field in section.content.fields)
            skir.FieldValue(name: field.name, value: both(field)),
        ],
      ),
    );
  }

  /// A field that links to one resource and could hold a link to [resource].
  skir.ValueLocation? linkTo(skir.ResourceId resource) {
    final catalog = document.catalog;
    final type = document.resource(resource)?.configuration;
    if (type == null) return null;
    final kinds = catalog.nominalDefinitions(type);
    final owners = {
      for (final ownership in catalog.ownershipRelations) ownership.member.id,
    };
    return _linkField(
      document,
      (binding) =>
          !binding.containsCollection &&
          !owners.contains(binding.endpoint) &&
          kinds.contains(binding.target.definition),
    );
  }
}

/// The first field of [document] that holds links as a binding does that
/// [fits], and that a person gets to without going into a list.
skir.ValueLocation? _linkField(
  AuthoringDocument document,
  bool Function(skir.EndpointBindingTemplate binding) fits,
) {
  for (final entry in document.entries.values) {
    for (final binding in document.catalog.endpointBindings(
      entry.content.configuration,
    )) {
      if (!fits(binding.template)) continue;
      final path = [
        for (final segment in binding.template.relativePath.segments.takeWhile(
          (it) => it is skir.FieldPatternSegment_fieldWrapper,
        ))
          if (segment case skir.FieldPatternSegment_fieldWrapper(:final value))
            skir.PathSegment.createField(name: value.name),
      ];
      if (path.isEmpty) continue;
      return skir.ValueLocation(
        resource: entry.id,
        path: skir.ValuePath(segments: path),
      );
    }
  }
  return null;
}

/// One type or presentation of a catalog.
sealed class PublishedPart {
  const PublishedPart({
    required this.name,
    required this.source,
    required this.type,
    required this.example,
    required this.start,
  });

  final String name;
  final CatalogSource source;

  /// The type it is, or the one it presents. Null for a presentation of a whole
  /// kind of value, such as every list.
  final skir.PublishedType? type;
  final PartExample example;

  /// Where a value of it stands the way the Realm starts one, or null for what
  /// is no value or has no such place.
  final skir.ValueLocation? start;

  /// Tells it apart from every other part, also in a catalog made again.
  String get key;
}

final class PublishedTypePart extends PublishedPart {
  const PublishedTypePart({
    required super.name,
    required super.source,
    required skir.PublishedType super.type,
    required super.example,
    required super.start,
    required this.family,
  });

  /// What it is a kind of, by the name of the nearest type it extends, or how
  /// its values look when it extends nothing.
  final String family;

  @override
  String get key => "type ${type!.definition.id}";
}

/// How one place of the panel draws a type, such as the layout of a page.
final class PublishedLook extends PublishedPart {
  const PublishedLook({
    required super.name,
    required super.source,
    required super.type,
    required super.example,
    required super.start,
    required this.material,
  });

  final skir.PresentationMaterial material;

  skir.PresentationRole get role => material.role;

  @override
  String get key =>
      "look ${material.provider} ${material.role} ${material.target}";
}

/// What there is to see of a part.
sealed class PartExample {
  const PartExample();
}

/// It shows at [location] of the example content.
final class ShownPart extends PartExample {
  const ShownPart(this.location);

  final skir.ValueLocation location;
}

/// No example content has it, but a person can make a [type] in it to see it, as
/// with a type somebody just declared.
final class MadePart extends PartExample {
  const MadePart(this.type);

  final skir.TypeSelection type;
}

/// Nothing shows it, because of [reason].
final class UnseenPart extends PartExample {
  const UnseenPart(this.reason);

  final String reason;
}

/// One value of the example content.
typedef _Place = ({
  skir.ValueLocation location,
  skir.TypeSelection type,

  /// How far a person has to look for it: into an empty field, or into a value
  /// within a value.
  int depth,
});

/// Where something new can go.
extension PlacesForNew on AuthoringDocument {
  /// The first field that can hold a new [type], or null when nothing can.
  skir.ValueLocation? placeForNew(skir.TypeSelection type) {
    // Owners of one type all have the same fields.
    final asked = <skir.TypeSelection>{};
    for (final MapEntry(key: id, value: entry) in entries.entries) {
      if (!asked.add(entry.content.configuration)) continue;
      if (fieldForNew(type, id) case final field?) return field;
    }
    return null;
  }

  /// The field of [owner] that can hold a new [type].
  skir.ValueLocation? fieldForNew(
    skir.TypeSelection type,
    skir.ResourceId owner,
  ) {
    final kinds = catalog.nominalDefinitions(type);
    final configuration = resource(owner)!.configuration;
    for (final field in catalog.owningFields(configuration)) {
      final member = field.memberType;
      if ((member == null || kinds.contains(member)) &&
          catalog.canOwn(configuration, field.ownership, type)) {
        return skir.ValueLocation(resource: owner, path: field.path);
      }
    }
    return null;
  }
}

/// Where the example content holds what.
final class _Places {
  _Places(this.document, {Set<skir.ResourceId>? only}) {
    for (final entry in document.entries.values) {
      if (only != null && !only.contains(entry.id)) continue;
      final type = entry.content.configuration;
      _found(type, _at(entry.id, const []), 0);
      _fields(type, entry.id, const [], (name) {
        for (final field in entry.content.fields) {
          if (field.name == name) return field.value;
        }
        return null;
      });
    }
  }

  final AuthoringDocument document;
  CheckedEditorCatalog get catalog => document.catalog;

  final _byType = <skir.TypeSelection, _Place>{};

  late final _byDefinition = () {
    final nearest = <skir.TypeDefinitionId, _Place>{};
    for (final place in _byType.values) {
      for (final id in [
        place.type.definition,
        ...catalog.nominalDefinitions(place.type),
      ]) {
        final exact = id == place.type.definition;
        final known = nearest[id];
        final knownExact = known?.type.definition == id;
        if (known == null ||
            exact && !knownExact ||
            exact == knownExact && place.depth < known.depth) {
          nearest[id] = place;
        }
      }
    }
    return nearest;
  }();

  static skir.ValueLocation _at(
    skir.ResourceId resource,
    List<skir.PathSegment> path,
  ) => skir.ValueLocation(
    resource: resource,
    path: skir.ValuePath(segments: path),
  );

  void _found(skir.TypeSelection type, skir.ValueLocation location, int depth) {
    final known = _byType[type];
    if (known != null && known.depth <= depth) return;
    _byType[type] = (location: location, type: type, depth: depth);
  }

  void _fields(
    skir.TypeSelection type,
    skir.ResourceId resource,
    List<skir.PathSegment> path,
    skir.DataValue? Function(String name) read,
  ) {
    for (final field in catalog.fields(type)) {
      final declared = field.type;
      if (declared == null) continue;
      final name = field.template.key;
      _value(declared, read(name) ?? field.fallback?.value, resource, [
        ...path,
        skir.PathSegment.createField(name: name),
      ]);
    }
  }

  /// Notes what is at [path], and goes on into what it holds.
  void _value(
    skir.TypeUse declared,
    skir.DataValue? value,
    skir.ResourceId resource,
    List<skir.PathSegment> path,
  ) {
    if (declared case skir.TypeUse_nullableWrapper(value: final nullable)) {
      return _value(nullable.value, value, resource, path);
    }
    if (declared is! skir.TypeUse_namedWrapper) return;
    final actual = value?.authoredActualType;
    final empty =
        value == null ||
        value == skir.DataValue.null_ ||
        value == skir.DataValue.unfilled;
    for (final use in {declared.value, ?actual}) {
      _found(
        selectionOfUse(use),
        _at(resource, path),
        path.length + (empty ? 100 : 0),
      );
    }
    if (empty) return;
    final use = actual ?? declared.value;
    final type = selectionOfUse(use);
    switch (catalog.published(use.definition)?.definition.representation) {
      case skir.RepresentationTemplate_recordWrapper():
        _fields(type, resource, path, value.authoredField);
      case skir.RepresentationTemplate_sequenceWrapper(value: final sequence):
        final item = catalog.applyTemplate(sequence.item, type);
        if (item == null) return;
        for (final held in value.authoredItems ?? const <skir.ListItem>[]) {
          _value(item, held.value, resource, [
            ...path,
            skir.PathSegment.createItem(id: held.id),
          ]);
        }
      case skir.RepresentationTemplate_mappingWrapper(value: final mapping):
        final payload = value.authoredPayload;
        if (payload is! skir.DataValue_mapValueWrapper) return;
        final key = catalog.applyTemplate(mapping.key, type);
        final held = catalog.applyTemplate(mapping.value, type);
        for (final row in payload.value.rows) {
          final at = [...path, skir.PathSegment.createItem(id: row.id)];
          if (key != null) {
            _value(key, row.key, resource, [...at, skir.PathSegment.mapKey]);
          }
          if (held != null) {
            _value(held, row.value, resource, [
              ...at,
              skir.PathSegment.mapValue,
            ]);
          }
        }
      default:
    }
  }

  PublishedTypePart type(
    skir.PublishedType type,
    CatalogSources sources,
    _Places? starts,
  ) {
    final id = type.definition.id;
    final location =
        _byDefinition[id]?.location ??
        switch (type.definition.representation) {
          skir.RepresentationTemplate_linkWrapper(:final value) => _linkField(
            document,
            (binding) => binding.endpoint == value.endpoint,
          ),
          _ => null,
        };
    return PublishedTypePart(
      name: catalog.typeDefinitionName(id),
      source: sources.ofType(id),
      type: type,
      family: _family(type),
      start: starts?._startOf(id),
      example: switch ((location, _madeOf(id))) {
        (final location?, _) => ShownPart(location),
        (_, final made?) => MadePart(made),
        _ => UnseenPart(_whyUnseen(type)),
      },
    );
  }

  /// What a person can make that no example content has, with every choice of
  /// its type arguments and the field it goes in.
  late final List<(skir.TypeSelection, skir.ValueLocation?)> _absent = [
    for (final id in catalog.creatableTypes)
      if (_byDefinition[id]?.type.definition != id)
        for (final choice in catalog.creationChoices(id))
          if (catalog.isFullyChosen(choice.configuration))
            (choice.configuration, document.placeForNew(choice.configuration)),
  ];

  /// What of it the example content can hold.
  late final List<skir.TypeSelection> _onlyMade = [
    for (final (type, place) in _absent)
      if (place != null) type,
  ];

  /// What a person can make to see the type [id].
  skir.TypeSelection? _madeOf(skir.TypeDefinitionId id) =>
      _onlyMade.firstWhereOrNull((it) => it.definition == id) ??
      _onlyMade.firstWhereOrNull(
        (it) => catalog.nominalDefinitions(it).contains(id),
      );

  /// Where a value of exactly the type [id] stands.
  skir.ValueLocation? _startOf(skir.TypeDefinitionId id) {
    final place = _byDefinition[id];
    return place == null ||
            place.type.definition != id ||
            place.location.path.segments.isEmpty
        ? null
        : place.location;
  }

  String _family(skir.PublishedType type) {
    final parent = type.definition.parents.firstOrNull;
    if (parent != null) return catalog.typeDefinitionName(parent.definition);
    return switch (type.definition.representation) {
      skir.RepresentationTemplate_recordWrapper(:final value) =>
        value.form == skir.RecordForm.concrete ? "Values" : "Families",
      skir.RepresentationTemplate_scalarWrapper() => "Single values",
      skir.RepresentationTemplate_linkWrapper() => "Links",
      skir.RepresentationTemplate_sequenceWrapper() ||
      skir.RepresentationTemplate_mappingWrapper() => "Collections",
      _ => "Values",
    };
  }

  /// Why no example content holds a value of [type], as far as the catalog
  /// itself can tell.
  String _whyUnseen(skir.PublishedType type) {
    final id = type.definition.id;
    if (type.status case skir.DeclarationStatus_unavailableWrapper()) {
      return "The Realm reported a problem with this type, so nothing can use "
          "it.";
    }
    if (_absent.any((it) => catalog.nominalDefinitions(it.$1).contains(id))) {
      return "A person can make one, but nothing in the example content can "
          "hold it.";
    }
    final representation = type.definition.representation;
    if (representation is skir.RepresentationTemplate_linkWrapper) {
      return "It is the far side of a link. No field of the example content "
          "holds it, so there is nothing to look at.";
    }
    if (catalog.hasKinds(id) && _kindsOf(id).isEmpty) {
      return "It only has a use once an extension adds a kind of it, and none "
          "of these extensions does.";
    }
    if (type.definition.parameters.isNotEmpty) {
      return "It is always about another type, and no field of the example "
          "content holds one.";
    }
    return "No field of the example content holds it, or any kind of it.";
  }

  /// The types that are a kind of [id] and can have a value themselves.
  Iterable<skir.TypeDefinitionId> _kindsOf(skir.TypeDefinitionId id) => catalog
      .snapshot
      .types
      .map((it) => it.definition.id)
      .where(
        (other) =>
            other != id &&
            !catalog.hasKinds(other) &&
            catalog.isNominalSubtype(other, id),
      );

  PublishedLook look(
    skir.PresentationMaterial material,
    CatalogSources sources,
    _Places? starts,
  ) {
    final target = switch (material.target) {
      skir.PresentationTarget_namedWrapper(:final value) => value.definition,
      _ => null,
    };
    return PublishedLook(
      name: target == null
          ? material.provider.name
          : catalog.typeDefinitionName(target),
      source: sources.ofPresentation(material.provider),
      type: target == null ? null : catalog.published(target),
      material: material,
      example: _exampleOf(material, target),
      start: switch (starts?._exampleOf(material, target)) {
        ShownPart(:final location) when location.path.segments.isNotEmpty =>
          location,
        _ => null,
      },
    );
  }

  PartExample _exampleOf(
    skir.PresentationMaterial material,
    skir.TypeDefinitionId? target,
  ) {
    _Place? nearest;
    var replaced = false;
    for (final place in _byType.values) {
      if (target != null &&
          !catalog.nominalDefinitions(place.type).contains(target)) {
        continue;
      }
      if (material.role != skir.PresentationRole.inspector &&
          place.location.path.segments.isNotEmpty) {
        continue;
      }
      if (nearest != null && nearest.depth <= place.depth) continue;
      switch (catalog.selectPresentation(place.type, material.role)) {
        case SelectedEditorPresentation(material: final picked)
            when picked == material:
          nearest = place;
        case SelectedEditorPresentation():
          replaced = true;
        default:
      }
    }
    if (nearest != null) return ShownPart(nearest.location);
    for (final type in _onlyMade) {
      if (catalog.selectPresentation(type, material.role)
          case SelectedEditorPresentation(material: final picked)
          when picked == material) {
        return MadePart(type);
      }
    }
    if (replaced) {
      return const UnseenPart(
        "The catalog has another presentation for the same type and place, and "
        "the panel picks that one everywhere in the example content.",
      );
    }
    return UnseenPart(switch (target) {
      final target? when _byDefinition[target] == null => _whyUnseen(
        catalog.published(target)!,
      ),
      _ => "No example content holds something the panel would draw this way.",
    });
  }
}
