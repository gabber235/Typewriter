import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/catalog_facts.dart";
import "package:widgetbook_workspace/data/authoring/drawn_fields.dart";

/// Everything a Realm publishes, each part with the place that shows it or the
/// reason nothing does.
///
/// It is read from the generated catalog and the example content alone. What
/// Kotlin adds, renames or takes away shows here after the next
/// `cargo xtask generate panel`, without a change in Dart.
final class PublishedCatalog {
  const PublishedCatalog._(
    this.document,
    this.parts, {
    required this.madeUp,
    required this._links,
  });

  /// Reads [definitions] over their own content and [others], whose types are
  /// all among the published ones. [values] holds a value of every kind the way
  /// the Realm starts it.
  ///
  /// It takes seconds, so it goes in small steps. Each tells how much is done,
  /// and the last one has the catalog.
  static Iterable<({double done, PublishedCatalog? catalog})> read(
    ExampleDefinitions definitions, {
    Iterable<ExampleContent> others = const [],
    ExampleContent? values,
  }) sync* {
    final contents = [
      definitions.content.document,
      for (final other in others) other.document,
    ];
    final madeUp = Set<skir.ResourceId>.unmodifiable(
      {...?values?.document.entries.keys}
          .difference({for (final it in contents) ...it.entries.keys}),
    );
    final document = [...contents, ?values?.document].reduce(_together);
    final drawn = DrawnFields(document.catalog);
    final places = _Places(document, drawn, madeUp: madeUp);
    final starts = values == null
        ? null
        : _Places(document, drawn, madeUp: madeUp);
    final (:presentationMaterials, :types) = (
      presentationMaterials: definitions.catalog.snapshot.presentationMaterials,
      types: definitions.catalog.snapshot.types,
    );
    final entries = document.entries.values;
    final steps =
        entries.length +
        madeUp.length +
        presentationMaterials.length +
        types.length;
    var step = 0;
    ({double done, PublishedCatalog? catalog}) next() =>
        (done: ++step / steps, catalog: null);

    for (final entry in entries) {
      places.note(entry);
      yield next();
    }
    for (final entry in entries) {
      if (!madeUp.contains(entry.id)) continue;
      starts?.note(entry);
      yield next();
    }
    final parts = <PublishedPart>[];
    for (final material in presentationMaterials) {
      parts.add(places.look(material, definitions.sources, starts));
      yield next();
    }
    for (final type in types) {
      parts.add(places.type(type, definitions.sources, starts));
      yield next();
    }
    yield (
      done: 1,
      catalog: PublishedCatalog._(
        document,
        List.unmodifiable(parts),
        links: places.links,
        madeUp: madeUp,
      ),
    );
  }

  /// Where every example is.
  final AuthoringDocument document;

  /// Every presentation and then every type, in the order of the catalog.
  final List<PublishedPart> parts;

  /// What is only in [document] to have a value of every kind. Nobody filled
  /// those values in, so most of them miss something.
  final Set<skir.ResourceId> madeUp;

  final _ShownLinks _links;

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

  /// The nearest link a form shows that could lead to [resource].
  skir.ValueLocation? linkTo(skir.ResourceId resource) {
    final type = document.resource(resource)?.configuration;
    return type == null ? null : _links.towards(type)?.at;
  }
}

/// Every link that a form shows and somebody wrote. What the generated values
/// link to is not chosen yet, so nothing can be picked there.
final class _ShownLinks {
  _ShownLinks(this.catalog);

  final CheckedEditorCatalog catalog;

  /// The nearest link of each that leads to the same.
  final _all = <skir.ResourceMatch, ({skir.ValueLocation at, int distance})>{};

  late final _owning = {
    for (final ownership in catalog.ownershipRelations) ...[
      ownership.member.id,
      ownership.owner.id,
    ],
  };

  /// Notes the [link] at [location], whose own type is [type].
  void add(
    skir.LinkRepresentationTemplate link,
    skir.TypeSelection type,
    skir.ValueLocation location,
  ) {
    // It mostly leads to what its type argument says.
    final target = catalog.applyMatch(link.target, type);
    if (target == null) return;
    final distance =
        location.path.segments.length +
        // Nobody first thinks of moving something to another owner.
        (_owning.contains(link.endpoint) ? 50 : 0);
    final known = _all[target];
    if (known != null && known.distance <= distance) return;
    _all[target] = (at: location, distance: distance);
  }

  /// The nearest one that could lead to a [type].
  ({skir.ValueLocation at, int distance})? towards(skir.TypeSelection type) =>
      _towards.putIfAbsent(type, () => _nearestTo(type));
  final _towards =
      <skir.TypeSelection, ({skir.ValueLocation at, int distance})?>{};

  ({skir.ValueLocation at, int distance})? _nearestTo(
    skir.TypeSelection type,
  ) => minBy(
    _all.entries
        .where((it) => catalog.fits(type, it.key) == ResourceFit.yes)
        .map((it) => it.value),
    (it) => it.distance,
  );
}

/// Where the first value is that [pattern] describes, or null when the lists on
/// the way there are empty.
List<skir.PathSegment>? _firstAt(
  skir.AuthoringResource entry,
  Iterable<skir.FieldPatternSegment> pattern,
) {
  final path = <skir.PathSegment>[];
  skir.DataValue? value;
  for (final segment in pattern) {
    switch (segment) {
      case skir.FieldPatternSegment_fieldWrapper(value: final field):
        value = path.isEmpty
            ? entry.content.fields
                  .firstWhereOrNull((it) => it.name == field.name)
                  ?.value
            : value?.authoredField(field.name);
        path.add(skir.PathSegment.createField(name: field.name));
      case skir.FieldPatternSegment.items:
        final item = value?.authoredItems?.firstOrNull;
        if (item == null) return null;
        value = item.value;
        path.add(skir.PathSegment.createItem(id: item.id));
      default:
        return null;
    }
  }
  return path.isEmpty ? null : path;
}

/// One type or presentation of a catalog.
sealed class PublishedPart {
  const PublishedPart({
    required this.name,
    required this.source,
    required this.type,
    required this.about,
    required this.example,
    required this.start,
  });

  final String name;
  final CatalogSource source;

  /// The type it is, or the one it presents. Null for a presentation of a whole
  /// kind of value, such as every list.
  final skir.PublishedType? type;
  final PartExample example;

  /// What its declaration says it is for, or else what the catalog itself tells
  /// about it.
  final String about;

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
    required super.about,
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
    required super.about,
    required super.example,
    required super.start,
    required this.material,
    required this.declared,
  });

  final skir.PresentationMaterial material;

  /// The Kotlin code that declares it, for who wants to change it.
  final String declared;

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

  /// How far a person has to look for it, such as into a value within a value.
  /// What is empty tells little, so it comes last.
  int distance,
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

/// A [place] with what its type is and how the panel draws it.
final class _PlaceOfType {
  _PlaceOfType(this._catalog, this.place);

  final CheckedEditorCatalog _catalog;
  final _Place place;

  /// The type itself and every type it is a kind of.
  late final kinds = _catalog.nominalDefinitions(place.type);

  final _drawn = <skir.PresentationRole, EditorPresentationSelection>{};

  EditorPresentationSelection drawnAs(skir.PresentationRole role) =>
      _drawn[role] ??= _catalog.selectPresentation(place.type, role);
}

/// Where the example content holds what.
final class _Places {
  _Places(this.document, this._drawn, {required this.madeUp});

  /// Notes everything [entry] holds. It has to have noted all of them before it
  /// is asked about a part.
  void note(skir.AuthoringResource entry) {
    final type = entry.content.configuration;
    final holds = document.relations.ownedBy(entry.id).isNotEmpty;
    final shown = _opens(entry.id);
    final place = (
      location: _at(entry.id, const []),
      type: type,
      distance: holds ? 0 : 1,
    );
    _found(type, place.location, place.distance, shown: shown);
    if (shown) _drawnWith(_drawn.inspectorOf(type), type, place);
    final fields = {
      for (final field in catalog.fieldsInEffect(entry.content))
        field.name: field.value,
    };
    _fields(type, entry.id, const [], (name) => fields[name], shown: shown);
  }

  final AuthoringDocument document;

  /// What only the generated values hold.
  final Set<skir.ResourceId> madeUp;
  CheckedEditorCatalog get catalog => document.catalog;

  final DrawnFields _drawn;
  late final _facts = CatalogFacts(document);

  final _byType = <skir.TypeSelection, _Place>{};

  /// Every link a form shows.
  late final links = _ShownLinks(catalog);

  /// Whether it is inside a formula, which shows what it links to as text.
  var _inFormula = false;

  /// The nearest place whose form each layout is in.
  /// They are all those of the catalog itself, and comparing two whole layouts
  /// is slow.
  final _inForm = Map<skir.PresentationMaterial, _Place>.identity();

  /// Where a form offers a layout for another kind than the value there is.
  final _otherKind =
      <
        skir.PresentationId,
        ({skir.TypeDefinitionId kind, skir.ValueLocation at})
      >{};

  /// The empty lists on a form, by what they could hold.
  final _emptyLists = <skir.TypeDefinitionId, skir.ValueLocation>{};

  /// Where the content has what no form of the panel shows.
  final _unshown = <skir.TypeSelection, skir.ValueLocation>{};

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
            exact == knownExact && place.distance < known.distance) {
          nearest[id] = place;
        }
      }
    }
    return nearest;
  }();

  /// The nearest place of each type. Every layout is compared with all of them.
  late final _everyPlace = [
    for (final place in _byType.values) _PlaceOfType(catalog, place),
  ];

  static skir.ValueLocation _at(
    skir.ResourceId resource,
    List<skir.PathSegment> path,
  ) => skir.ValueLocation(
    resource: resource,
    path: skir.ValuePath(segments: path),
  );

  /// Whether the panel has a page that shows [resource]. A page that is a form
  /// itself has no inspector beside it for what belongs to it.
  bool _opens(skir.ResourceId resource) =>
      _opened.putIfAbsent(resource, () => _isOpened(resource));
  final _opened = <skir.ResourceId, bool>{};

  bool _isOpened(skir.ResourceId resource) => switch (document.open(resource)) {
    ResourceTarget(:final routed, selected: _?) => _showsMembers(routed),
    // The realm opens on its first section, and shows only what that holds.
    HomeTarget(selected: final selected?) =>
      selected == document.homeSection ||
          document.relations.ownerOf(selected) == document.homeSection,
    _ => true,
  };

  /// Whether the page of [resource] shows what belongs to it.
  bool _showsMembers(skir.ResourceId resource) => catalog.declaresPresentation(
    document.resource(resource)!.configuration,
    skir.PresentationRole.workspace,
  );

  /// Whether a [type] gets a page of its own.
  bool _hasSurface(skir.TypeSelection type) =>
      catalog.declaresPresentation(type, skir.PresentationRole.workspace) ||
      catalog.declaresPresentation(type, skir.PresentationRole.navigator);

  /// Whether the page of [resource] draws it as a plain card, whatever layout a
  /// wider type than its own has for it.
  bool _isPlainCard(
    skir.ResourceId resource,
    skir.PresentationMaterial material,
  ) {
    if (material.role != skir.PresentationRole.item) return false;
    final owner = document.relations.ownerOf(resource);
    if (owner == null) return false;
    final page = catalog.selectPresentation(
      document.resource(owner)!.configuration,
      skir.PresentationRole.workspace,
    );
    if (page is! SelectedEditorPresentation) return false;
    final layout = page.material.layout.onlyResources?.layout;
    if (layout is! skir.ResourcesLayout_graphWrapper &&
        layout is! skir.ResourcesLayout_timelineWrapper) {
      return false;
    }
    return switch (material.target) {
      skir.PresentationTarget_namedWrapper(:final value) =>
        value.definition !=
            document.resource(resource)!.configuration.definition,
      _ => true,
    };
  }

  void _found(
    skir.TypeSelection type,
    skir.ValueLocation location,
    int distance, {
    required bool shown,
  }) {
    // Nobody looks for a page or a section inside a value of something else.
    if (location.path.segments.isNotEmpty && catalog.isResource(type)) return;
    if (!shown) {
      _unshown.putIfAbsent(type, () => location);
      return;
    }
    final known = _byType[type];
    if (known != null && known.distance <= distance) return;
    _byType[type] = (location: location, type: type, distance: distance);
  }

  /// Notes every layout in the form of what is at [place], which [material]
  /// draws as a [type].
  void _drawnWith(
    skir.PresentationMaterial? material,
    skir.TypeSelection type,
    _Place place, [
    Set<skir.PresentationId> around = const {},
  ]) {
    if (material == null || around.contains(material.provider)) return;
    final form = _drawn.drawnBy(material, type, actual: place.type);
    for (final (index, layout) in form.layouts.indexed) {
      // It shows best where the whole form is its own.
      final distance = place.distance + (index == 0 ? 0 : 50);
      final known = _inForm[layout];
      if (known == null || distance < known.distance) {
        _inForm[layout] = (
          location: place.location,
          type: place.type,
          distance: distance,
        );
      }
    }
    final within = {...around, for (final it in form.layouts) it.provider};
    if (form.handsOn) {
      _drawnWith(_drawn.inspectorOf(place.type), place.type, place, within);
    }
    for (final (:path, :layout, :kind) in form.inside) {
      final location = _at(place.location.resource, [
        ...place.location.path.segments,
        ...path,
      ]);
      final actual = path.isEmpty
          ? place.type
          : switch (document.read(location)) {
              PortablePathValue(:final value) =>
                switch (value.authoredActualType) {
                  final use? => selectionOfUse(use),
                  null => null,
                },
              PortablePathUnavailable() => null,
            };
      if (actual == null) continue;
      if (kind != null && kind != actual.definition) {
        _otherKind.putIfAbsent(layout, () => (kind: kind, at: location));
        continue;
      }
      _drawnWith(catalog.presentationMaterial(layout, actual), actual, (
        location: location,
        type: actual,
        distance: place.distance + path.length * 2,
      ), within);
    }
  }

  /// Notes the layouts for the value at [place], in a field for a [declared]
  /// value. The layout of a type with kinds comes before that of the kind,
  /// since it offers the others.
  void _valueDrawn(skir.TypeSelection declared, _Place place) {
    final open = catalog.hasKinds(declared.definition)
        ? _drawn.inspectorOf(declared)
        : null;
    open == null
        ? _drawnWith(_drawn.inspectorOf(place.type), place.type, place)
        : _drawnWith(open, declared, place);
  }

  void _fields(
    skir.TypeSelection type,
    skir.ResourceId resource,
    List<skir.PathSegment> path,
    skir.DataValue? Function(String name) read, {
    required bool shown,
    bool byValue = false,
  }) {
    final drawn = byValue ? const {"value"} : _drawn.of(type);
    final listed = byValue ? null : _drawn.listedByPanel(type);
    for (final field in catalog.fields(type)) {
      final declared = field.type;
      if (declared == null) continue;
      final name = field.template.key;
      _value(
        declared,
        read(name) ?? field.fallback?.value,
        resource,
        [...path, skir.PathSegment.createField(name: name)],
        shown: shown && drawn.contains(name),
        listed: name == listed,
      );
    }
  }

  /// Notes what is at [path], and goes on into what it holds. With [listed] the
  /// panel itself lists the items there, each by its value alone.
  void _value(
    skir.TypeUse declared,
    skir.DataValue? value,
    skir.ResourceId resource,
    List<skir.PathSegment> path, {
    required bool shown,
    bool listed = false,
    bool byValue = false,
  }) {
    if (declared case skir.TypeUse_nullableWrapper(value: final nullable)) {
      return _value(
        nullable.value,
        value,
        resource,
        path,
        shown: shown,
        listed: listed,
        byValue: byValue,
      );
    }
    if (declared is! skir.TypeUse_namedWrapper) return;
    final actual = value?.authoredActualType;
    final empty =
        value == null ||
        value == skir.DataValue.null_ ||
        value == skir.DataValue.unfilled;
    final holdsNothing = switch (value?.authoredPayload) {
      skir.DataValue_listValueWrapper(:final value) => value.items.isEmpty,
      skir.DataValue_setValueWrapper(:final value) => value.items.isEmpty,
      skir.DataValue_mapValueWrapper(:final value) => value.rows.isEmpty,
      _ => empty,
    };
    final location = _at(resource, path);
    final distance = path.length * 2 + (holdsNothing ? 100 : 0);
    for (final use in {declared.value, ?actual}) {
      _found(selectionOfUse(use), location, distance, shown: shown);
    }
    final missing = value == null || value == skir.DataValue.null_;
    if (shown && !missing && !_inFormula && !byValue) {
      _valueDrawn(selectionOfUse(declared.value), (
        location: location,
        type: selectionOfUse(actual ?? declared.value),
        distance: distance,
      ));
    }
    if (catalog.published(declared.value.definition)?.definition.representation
        case skir.RepresentationTemplate_linkWrapper(value: final link)
        when shown && !_inFormula && !madeUp.contains(resource)) {
      links.add(link, selectionOfUse(declared.value), _at(resource, path));
    }
    if (empty) return;
    final use = actual ?? declared.value;
    final type = selectionOfUse(use);
    switch (catalog.published(use.definition)?.definition.representation) {
      case skir.RepresentationTemplate_recordWrapper():
        final outside = _inFormula;
        _inFormula |= type.definition == skir.formulaUse.definition;
        _fields(
          type,
          resource,
          path,
          value.authoredField,
          shown: shown,
          byValue: byValue,
        );
        _inFormula = outside;
      case skir.RepresentationTemplate_sequenceWrapper(value: final sequence):
        final item = catalog.applyTemplate(sequence.item, type);
        if (item == null) return;
        if (shown && holdsNothing && !_inFormula) _couldHold(item, location);
        for (final held in value.authoredItems ?? const <skir.ListItem>[]) {
          _value(
            item,
            held.value,
            resource,
            [...path, skir.PathSegment.createItem(id: held.id)],
            shown: shown || listed,
            byValue: listed,
          );
        }
      case skir.RepresentationTemplate_mappingWrapper(value: final mapping):
        final payload = value.authoredPayload;
        if (payload is! skir.DataValue_mapValueWrapper) return;
        final key = catalog.applyTemplate(mapping.key, type);
        final held = catalog.applyTemplate(mapping.value, type);
        for (final row in payload.value.rows) {
          final at = [...path, skir.PathSegment.createItem(id: row.id)];
          if (key != null) {
            _value(key, row.key, resource, [
              ...at,
              skir.PathSegment.mapKey,
            ], shown: shown);
          }
          if (held != null) {
            _value(held, row.value, resource, [
              ...at,
              skir.PathSegment.mapValue,
            ], shown: shown);
          }
        }
      default:
    }
  }

  /// The first link of the content in a field its form shows, for each end a
  /// link can have.
  late final _shownLinks = () {
    final first = <skir.EndpointId, skir.ValueLocation>{};
    final known = <skir.TypeSelection, List<AppliedEndpointBinding>>{};
    for (final entry in document.entries.values) {
      if (!_opens(entry.id)) continue;
      final type = entry.content.configuration;
      for (final binding in known[type] ??= catalog.endpointBindings(type)) {
        final endpoint = binding.template.endpoint;
        if (first.containsKey(endpoint)) continue;
        final path = _firstAt(entry, binding.template.relativePath.segments);
        if (path == null) continue;
        if (path.first case skir.PathSegment_fieldWrapper(:final value)
            when _drawn.of(type).contains(value.name)) {
          first[endpoint] = _at(entry.id, path);
        }
      }
    }
    return first;
  }();

  /// Notes that the empty list at [location] could hold an [item].
  void _couldHold(skir.TypeUse item, skir.ValueLocation location) {
    if (item.withoutNullableWrappers case skir.TypeUse_namedWrapper(
      :final value,
    )) {
      final type = selectionOfUse(value);
      for (final id in [type.definition, ...catalog.nominalDefinitions(type)]) {
        _emptyLists.putIfAbsent(id, () => location);
      }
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
          skir.RepresentationTemplate_linkWrapper(:final value) =>
            _shownLinks[value.endpoint],
          _ => null,
        };
    return PublishedTypePart(
      name: _facts.nameOf(id),
      source: sources.ofType(id),
      type: type,
      about: _facts.about(type),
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

  /// What of it the example content can hold on a page that shows it.
  late final List<skir.TypeSelection> _onlyMade = [
    for (final (type, place) in _absent)
      if (place != null && (_hasSurface(type) || _showsMembers(place.resource)))
        type,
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
    if (_unshown.entries.firstWhereOrNull(
          (it) =>
              it.key.definition == id ||
              catalog.nominalDefinitions(it.key).contains(id),
        )
        case final place?) {
      return _opens(place.value.resource)
          ? "${_facts.placeName(place.value)} holds it, and no form of the "
                "panel shows that field."
          : _facts.pageless(place.value);
    }
    if (_absent.any((it) => catalog.nominalDefinitions(it.$1).contains(id))) {
      return "A person can make one, but nothing in the example content can "
          "hold it.";
    }
    if (_emptyLists[id] case final list?) {
      return "${_facts.placeName(list)} can hold it, and that list is empty "
          "everywhere in the example content.";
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
    final example = _exampleOf(material, target);
    return PublishedLook(
      name: _facts.lookNameOf(material),
      source: sources.ofPresentation(material.provider),
      type: target == null ? null : catalog.published(target),
      material: material,
      declared: _facts.declaredIn(material),
      about: [
        if (material.role == skir.PresentationRole.workspace)
          if (example case ShownPart(:final location))
            ?_emptyNote(location.resource),
        if (target != null) _facts.about(catalog.published(target)!),
      ].join("\n"),
      example: example,
      start: switch (material.role == skir.PresentationRole.inspector
          ? starts?._exampleOf(material, target)
          : null) {
        // Only a form shows values inside of something else.
        ShownPart(:final location) when location.path.segments.isNotEmpty =>
          location,
        _ => null,
      },
    );
  }

  /// Why the page of [resource] is empty, or null when it holds something.
  String? _emptyNote(skir.ResourceId resource) {
    final type = document.resource(resource)!.configuration;
    if (document.relations.ownedBy(resource).isNotEmpty ||
        catalog.owningFields(type).isEmpty) {
      return null;
    }
    return catalog.creatableTypes.any(
          (it) =>
              document.fieldForNew(catalog.beginSelection(it), resource) !=
              null,
        )
        ? "The example content has nothing on it yet."
        : "None of these extensions has anything to put on it yet, so it stays "
              "empty.";
  }

  /// The parts [material] says, when that is all it does: another layout asks
  /// for them, and says the rest. Null for a layout of its own.
  Set<skir.PresentationPartId>? _piecesOf(skir.PresentationMaterial material) {
    final declared = catalog.snapshot.presentations.firstWhereOrNull(
      (it) => it.id == material.provider,
    );
    if (declared == null || !declared.pieces) return null;
    final parts = <skir.PresentationPartId>{};
    void walk(skir.PresentationNode node) {
      switch (node.element) {
        case skir.PresentationElement_partWrapper(:final value)
            when value.body != null:
          parts.add(value.key);
        case skir.PresentationElement_partValueWrapper(:final value):
          parts.add(value.key);
        default:
      }
      node.nestedPresentationNodes.forEach(walk);
    }

    walk(material.layout);
    return parts;
  }

  /// The nearest thing that takes one of [pieces] from [material], and not from
  /// a type that is closer to its own.
  PartExample _exampleOfPieces(
    skir.PresentationMaterial material,
    skir.TypeDefinitionId? target,
    Set<skir.PresentationPartId> pieces,
  ) {
    bool takesOne(skir.TypeSelection type) => pieces.any((piece) {
      final drawn = catalog.partPresentation(type, piece, material.role);
      return switch (drawn) {
            SelectedEditorPartPresentation(material: final from) => identical(
              from,
              material,
            ),
            _ => false,
          } ||
          identical(
            catalog.partValue(type, piece, material.role).material,
            material,
          );
    });
    final users = [
      for (final found in _everyPlace)
        if (found.place.location.path.segments.isEmpty &&
            (target == null || found.kinds.contains(target)))
          found,
    ];
    final takes = users
        .where((found) => takesOne(found.place.type))
        .sortedBy<num>((found) => found.place.distance)
        .firstOrNull;
    if (takes != null) return ShownPart(takes.place.location);
    for (final type in _onlyMade) {
      if (target != null &&
          !catalog.nominalDefinitions(type).contains(target)) {
        continue;
      }
      if (takesOne(type)) return MadePart(type);
    }
    return UnseenPart(
      users.isEmpty
          ? "The example content has nothing like this yet."
          : "Everything like this in the example content says these parts "
                "itself, so these are never needed.",
    );
  }

  PartExample _exampleOf(
    skir.PresentationMaterial material,
    skir.TypeDefinitionId? target,
  ) {
    if (material.role == skir.PresentationRole.inspector) {
      if (_inForm[material] case final place?) return ShownPart(place.location);
      if (_otherKind[material.provider] case final other?) {
        return UnseenPart(
          "${_facts.placeName(other.at)} shows it once "
          "${catalog.typeDefinitionName(other.kind)} is chosen there. The "
          "example content has something else there.",
        );
      }
    }
    if (_piecesOf(material) case final pieces?) {
      return _exampleOfPieces(material, target, pieces);
    }
    final picked = material.role == skir.PresentationRole.referencePickerResult;
    ({_Place place, int distance})? nearest;
    var replaced = false;
    var unlinked = false;
    var plain = false;
    for (final found in _everyPlace) {
      final place = found.place;
      if (target != null && !found.kinds.contains(target)) continue;
      if (material.role != skir.PresentationRole.inspector &&
          place.location.path.segments.isNotEmpty) {
        continue;
      }
      // A picker is as near as the link that opens it.
      final distance = picked
          ? links.towards(place.type)?.distance
          : place.distance;
      if (nearest != null && distance != null && nearest.distance <= distance) {
        continue;
      }
      switch (found.drawnAs(material.role)) {
        case SelectedEditorPresentation(material: final drawn)
            when drawn == material:
          if (distance == null) {
            unlinked = true;
          } else if (material.role == skir.PresentationRole.inspector) {
            // It is not in the form of any of these.
            replaced = true;
          } else if (_isPlainCard(place.location.resource, material)) {
            plain = true;
          } else {
            nearest = (place: place, distance: distance);
          }
        case SelectedEditorPresentation():
          replaced = true;
        default:
      }
    }
    if (nearest != null) return ShownPart(nearest.place.location);
    if (unlinked) {
      return const UnseenPart(
        "No form of the example content has a link that can lead to one, so no "
        "picker offers it.",
      );
    }
    if (plain) {
      return const UnseenPart(
        "A page draws what it holds as a plain card, unless its own type says "
        "how it looks. This layout is for a wider type, so no page uses it.",
      );
    }
    for (final type in _onlyMade) {
      if (picked && links.towards(type) == null) continue;
      if (catalog.selectPresentation(type, material.role)
          case SelectedEditorPresentation(material: final drawn)
          when drawn == material) {
        return MadePart(type);
      }
    }
    if (replaced) {
      return const UnseenPart(
        "Everything like this in the example content has a layout of its own "
        "here, so the panel never falls back to this one.",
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
