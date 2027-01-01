import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "checked_editor_catalog.freezed.dart";
part "inherited_inspector_catalog.dart";
part "realm_structure.dart";
part "field_presentation_catalog.dart";
part "reference_discovery_catalog.dart";

final _patchId = skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(namespace: "typewriter", name: "Patch"),
  revision: 1,
);

final _rangeId = skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(
    namespace: "typewriter",
    name: "IntRange",
  ),
  revision: 1,
);

extension PatchApplication on skir.NamedTypeUse {
  bool get isPatch => definition == _patchId && arguments.length == 1;
}

final class AppliedEditorField {
  const AppliedEditorField({
    required this.template,
    required this.type,
    this.fallback,
  });

  final skir.EffectiveFieldTemplate template;
  final skir.FieldDefault? fallback;
  final skir.TypeUse? type;
}

final class AppliedEndpointBinding {
  const AppliedEndpointBinding({
    required this.template,
    required this.containingResource,
    required this.target,
  });

  final skir.EndpointBindingTemplate template;
  final skir.NamedTypeUse? containingResource;
  final skir.ResourceMatch? target;

  bool get isAvailable => containingResource != null && target != null;
}

/// Whether a resource fits a [skir.ResourceMatch]: yes, no, or not until a
/// creator chooses more arguments.
enum ResourceFit { yes, no, undecided }

extension ResourceMatchTemplateDefinition on skir.ResourceMatchTemplate {
  /// The definition this template names, or null for every resource and for
  /// a type that is a bare parameter.
  skir.TypeDefinitionId? get definition => switch (this) {
    skir.ResourceMatchTemplate_typeWrapper(
      value: skir.TypeTemplate_namedWrapper(:final value),
    ) =>
      value.definition,
    skir.ResourceMatchTemplate_definitionWrapper(:final value) => value,
    _ => null,
  };
}

/// Interprets one published editor catalog snapshot for panel consumers.
///
/// Published types already contain effective fields and ancestor templates.
/// This owner applies their generic arguments, checks readiness and readability,
/// resolves reference contracts and selects presentation material. It also
/// exposes canonical read models from their reserved namespace. It does not
/// fetch catalogs or own editable resource state.
///
/// Presentation selection distinguishes absence, ambiguity and invalid material.
/// Specificity precedes priority, and role fallback advances only when a role
/// has no match. Invalid or conflicting winners stay visible as failures.
/// Cached expression and inheritance checks belong to this snapshot instance.
final class CheckedEditorCatalog {
  CheckedEditorCatalog(this.snapshot)
    : _types = {
        for (final published in snapshot.types)
          published.definition.id: published,
      },
      _base = null,
      content = null {
    for (final id in _types.keys) {
      if (id.typeId case skir.TypeId_qualifiedWrapper(:final value)
          when value.namespace == canonicalReadNamespace) {
        throw const FormatException(
          "Authored declarations cannot use the reserved canonical read namespace",
        );
      }
    }
  }

  CheckedEditorCatalog._over(CheckedEditorCatalog this._base, this.content)
    : snapshot = _base.snapshot,
      _types = _base._types;

  final skir.EditorCatalog snapshot;
  final Map<skir.TypeDefinitionId, skir.PublishedType> _types;

  /// The catalog this one adds [content] to, whose checks it shares.
  final CheckedEditorCatalog? _base;

  /// What the Realm said the types mean that content decides, or null for a
  /// catalog that knows only what is published.
  final ContentTypes? content;

  CheckedEditorCatalog? _latest;

  /// This catalog, which also knows what [content] says.
  CheckedEditorCatalog withContent(ContentTypes content) {
    if (_base case final base?) return base.withContent(content);
    if (_latest case final latest? when latest.content == content) {
      return latest;
    }
    return _latest = CheckedEditorCatalog._over(this, content);
  }

  /// The type of [resource], which holds [selection]: what a creator chose, and
  /// what [resource] computes for every parameter that nobody chooses.
  skir.TypeSelection heldBy(
    skir.ResourceId resource,
    skir.TypeSelection selection,
  ) => selection.heldBy(resource, selected(selection));

  /// Whether [record] is of, or holds, a type that the content of a resource
  /// decides.
  bool namesContentTypes(skir.AuthoringRecord record) =>
      (selected(record.configuration)?.definition.parameters
              .any((it) => it.derived) ??
          false) ||
      record.configuration.arguments.any((it) => it.type.namesContent) ||
      record.fields.any((it) => it.value.namesContentTypes);

  /// Why nobody can tell yet what [type] is, or null when it is known, also to
  /// a catalog that never asks.
  UndecidedType? undecided(skir.TypeUse? type) =>
      type == null ? null : content?.undecided(type);

  /// Whether nobody can tell yet what [type] itself is, so nothing can show a
  /// value of it.
  bool isOpen(skir.TypeUse type) => switch (type) {
    skir.TypeUse_nullableWrapper(:final value) => isOpen(value.value),
    skir.TypeUse_namedWrapper(:final value) =>
      value.definition.typeId is skir.TypeId_contentWrapper &&
          published(value.definition) == null,
    _ => false,
  };

  skir.PublishedType? published(skir.TypeDefinitionId id) =>
      _types[id] ?? content?.declared(id) ?? canonicalReadModels.published(id);

  skir.TypeUse? _follow(skir.TypeUse? use) =>
      use == null ? null : content?.follow(use) ?? use;

  /// Whether a value of the record type [id] is of one of several kinds, which
  /// others may add to or which its declaration lists.
  bool hasKinds(skir.TypeDefinitionId id) =>
      switch (published(id)?.definition.representation) {
        skir.RepresentationTemplate_recordWrapper(:final value) =>
          value.form == skir.RecordForm.open ||
              value.form is skir.RecordForm_closedWrapper,
        _ => false,
      };

  skir.TypeDisplay? typeDisplay(skir.TypeDefinitionId id) =>
      published(id)?.display;

  skir.TypeDisplay? selectionDisplay(skir.TypeSelection selection) =>
      selected(selection)?.display;

  String typeDefinitionName(skir.TypeDefinitionId definition) {
    final displayName = typeDisplay(definition)?.name.trim();
    if (displayName != null && displayName.isNotEmpty) return displayName;
    return switch (definition.typeId) {
      skir.TypeId_qualifiedWrapper(:final value) => value.name,
      skir.TypeId_declaredWrapper(:final value) => value.value,
      skir.TypeId_memberWrapper(:final value) => value.name,
      skir.TypeId_contentWrapper() => "Custom type",
      _ => "Unknown type",
    };
  }

  /// The name of [type]. A type that a resource holds is called what [nameOf]
  /// calls that resource, so it follows a rename.
  String typeUseName(
    skir.TypeUse type, {
    String Function(skir.ResourceId resource)? nameOf,
  }) => switch (type) {
    skir.TypeUse_namedWrapper(:final value) => _namedTypeName(value, nameOf),
    skir.TypeUse_nullableWrapper(:final value) =>
      "${typeUseName(value.value, nameOf: nameOf)} or empty",
    skir.TypeUse_scalarWrapper(:final value) => _scalarName(value),
    skir.TypeUse_functionWrapper(:final value) =>
      "(${value.parameters.map((parameter) => "${parameter.name}: ${typeUseName(parameter.type, nameOf: nameOf)}").join(", ")}) -> ${typeUseName(value.result, nameOf: nameOf)}",
    _ => "Unknown type",
  };

  /// The name of what [selection] chooses, as [typeUseName] calls a type.
  String typeSelectionName(
    skir.TypeSelection selection, {
    String Function(skir.ResourceId resource)? nameOf,
  }) {
    // A derived argument is not chosen, so it is no part of the name.
    final derives =
        selection
            .parametersIn(selected(selection))
            ?.any((parameter) => parameter.derived) ??
        false;
    final complete = derives ? null : completeUse(selection);
    return complete == null
        ? _pendingTypeName(selection, nameOf)
        : _namedTypeName(complete, nameOf);
  }

  /// Whether a creator has chosen everything [selection] needs: an argument
  /// for every parameter of its definition that is not derived.
  bool isFullyChosen(skir.TypeSelection selection) =>
      selection.isFullyChosenIn(selected(selection));

  /// The fully applied type the creator's choices in [selection] make, or
  /// null while one is missing or a parameter of its definition is derived.
  skir.NamedTypeUse? completeUse(skir.TypeSelection selection) =>
      selection.completeUseIn(selected(selection));

  String _namedTypeName(
    skir.NamedTypeUse type,
    String Function(skir.ResourceId resource)? nameOf,
  ) {
    if (type.definition.typeId case skir.TypeId_contentWrapper(:final value)
        when nameOf != null) {
      return nameOf(value.resource);
    }
    final arguments = type.arguments.toList(growable: false);
    final standsForArgument =
        type.definition == thingDefinition ||
        type.definition == snapshot.reuse.used;
    if (standsForArgument && arguments.length == 1) {
      return typeUseName(arguments.single, nameOf: nameOf);
    }
    final name = typeDefinitionName(type.definition);
    if (arguments.isEmpty) return name;
    return "$name<${arguments.map((argument) => typeUseName(argument, nameOf: nameOf)).join(", ")}>";
  }

  /// The name of [type] with the arguments a creator chooses, each chosen
  /// one by name and each missing one as Unfilled. Derived parameters are not
  /// chosen, so they are not shown.
  String _pendingTypeName(
    skir.TypeSelection type,
    String Function(skir.ResourceId resource)? nameOf,
  ) {
    final name = typeDefinitionName(type.definition);
    final chosen = [
      for (final (index, parameter)
          in (type.parametersIn(selected(type)) ?? const []).indexed)
        if (!parameter.derived)
          switch (type.chosenAt(index)) {
            final value? => typeUseName(value, nameOf: nameOf),
            null => "not chosen",
          },
    ];
    if (chosen.isEmpty) return name;
    return "$name<${chosen.join(", ")}>";
  }

  String _scalarName(skir.ScalarKind scalar) => switch (scalar) {
    skir.ScalarKind.unit => "Nothing",
    skir.ScalarKind.boolean => "Yes or no",
    skir.ScalarKind.text => "Text",
    skir.ScalarKind.bytes => "Raw data",
    skir.ScalarKind.decimal => "Exact number",
    skir.ScalarKind.timestamp => "Date and time",
    skir.ScalarKind.duration => "Length of time",
    skir.ScalarKind.type => "Kind",
    skir.ScalarKind.valueLocation => "Place",
    skir.ScalarKind_integerWrapper(:final value) => switch (value.width) {
      skir.IntegerWidth.signedEight => "Whole number, -128 to 127",
      skir.IntegerWidth.signedSixteen => "Whole number, -32,768 to 32,767",
      skir.IntegerWidth.signedThirtyTwo => "Whole number",
      skir.IntegerWidth.signedSixtyFour => "Very big whole number",
      skir.IntegerWidth.unsignedEight => "Whole number, 0 to 255",
      skir.IntegerWidth.unsignedSixteen => "Whole number, 0 to 65,535",
      skir.IntegerWidth.unsignedThirtyTwo => "Whole number, 0 or more",
      skir.IntegerWidth.unsignedSixtyFour => "Very big whole number, 0 or more",
      _ => "Whole number",
    },
    skir.ScalarKind_floatWrapper(:final value) => switch (value.width) {
      skir.FloatWidth.thirtyTwo => "Number, less exact",
      skir.FloatWidth.sixtyFour => "Number",
      _ => "Number",
    },
    _ => "Unknown type",
  };

  late final Map<skir.PresentationMaterial, CheckedInheritableLayout>
  _inheritableViews =
      _base?._inheritableViews ??
      {
        for (final material in snapshot.presentationMaterials)
          material: _checkInheritableLayout(material),
      };

  /// Every card of a page asks for its pieces each time it is built, and the
  /// answer only depends on this catalog.
  final Map<
    (skir.TypeSelection, skir.PresentationPartId, skir.PresentationRole),
    EditorPartValue
  >
  _partValues = {};
  final Map<
    (skir.TypeSelection, skir.PresentationPartId, skir.PresentationRole),
    EditorPartPresentationSelection
  >
  _parts = {};
  final Map<(skir.TypeSelection, skir.PresentationId), bool> _piecesChanged =
      {};

  late final Map<skir.PresentationMaterial, List<_CheckedFieldPresentation>>
  _fieldPresentationIndex =
      _base?._fieldPresentationIndex ??
      {
        for (final material in snapshot.presentationMaterials)
          material: _checkFieldPresentations(material),
      };

  skir.TypeUse? applyTemplate(
    skir.TypeTemplate template,
    skir.TypeSelection containing,
  ) {
    final definition = selected(containing);
    if (definition == null) return null;
    return _follow(_apply(template, _bindings(containing, definition)));
  }

  /// The match [template] names under the arguments [containing] binds, or
  /// null while a type it names needs an argument [containing] leaves open or
  /// is not a named type.
  skir.ResourceMatch? applyMatch(
    skir.ResourceMatchTemplate template,
    skir.TypeSelection containing,
  ) {
    final definition = selected(containing);
    if (definition == null) return null;
    return _applyMatch(template, _bindings(containing, definition));
  }

  skir.TypeUse? concreteType(skir.TypeTemplate template) =>
      _concreteTemplateType(template);

  /// The type of a binding a presentation declares: [template] closed over
  /// the type arguments of the material [subject], or taken as written when
  /// there is no subject. Null when the catalog cannot apply it, such as for
  /// a pending subject argument.
  skir.TypeUse? declaredBindingType(
    skir.TypeTemplate template,
    skir.TypeSelection? subject,
  ) => subject == null
      ? concreteType(template)
      : applyTemplate(template, subject);

  /// The published placement field of the selected type, or null when the
  /// type declares none. Layout reads and writes go through this path instead
  /// of assuming a field name.
  skir.ValuePath? placementField(skir.TypeSelection selection) =>
      selected(selection)?.placementField;

  skir.PublishedType? selected(skir.TypeSelection selection) =>
      published(selection.definition);

  /// The [fields] in the order a person looks for them: what makes this type
  /// what it is, then what it shares with others, and last where it sits.
  List<AppliedEditorField> fieldsInReadingOrder(skir.TypeSelection selection) {
    final declared = switch (selected(selection)?.definition.representation) {
      skir.RepresentationTemplate_recordWrapper(:final value) => [
        for (final field in value.fields) field.owner.name,
      ],
      _ => const <String>[],
    };
    final all = fields(selection).sortedBy<num>((field) {
      final at = declared.indexOf(field.template.key);
      return at < 0 ? declared.length : at;
    });
    final ancestors = [
      for (final ancestor
          in selected(selection)?.ancestorTemplates ??
              const <skir.NamedTypeTemplate>[])
        ?published(ancestor.definition),
    ];
    if (ancestors.isEmpty) return all;
    Set<String> keys(skir.PublishedType type) => {
      for (final field in type.effectiveFields) field.key,
    };
    final shared = ancestors.expand(keys).toSet();
    // The most general type with a place says all there is about the place.
    final placing = ancestors
        .where((ancestor) => ancestor.placementField != null)
        .map(keys)
        .fold<Set<String>?>(
          null,
          (least, it) => least == null || it.length < least.length ? it : least,
        );
    int rank(String key) => switch (key) {
      _ when placing?.contains(key) ?? false => 2,
      _ when shared.contains(key) => 1,
      _ => 0,
    };
    return [
      for (var at = 0; at < 3; at++)
        ...all.where((field) => rank(field.template.key) == at),
    ];
  }

  /// Applies effective field templates to the chosen type arguments.
  /// Unfinished arguments leave individual field types unavailable; missing or
  /// unready declarations expose no fields.
  List<AppliedEditorField> fields(skir.TypeSelection selection) {
    final definition = selected(selection);
    if (definition == null ||
        definition.status != skir.DeclarationStatus.ready) {
      return const [];
    }
    if (selection.definition == _patchId) {
      final use = completeUse(selection);
      if (use == null || !use.isPatch) return const [];
      final target = use.arguments.single;
      if (target is! skir.TypeUse_namedWrapper ||
          !_canContribute(target.value.definition)) {
        return const [];
      }
      return fields(selectionOfUse(target.value))
          .map(_contribution)
          .toList(growable: false);
    }
    final bindings = _bindings(selection, definition);
    return [
      for (final field in definition.effectiveFields)
        AppliedEditorField(
          template: field,
          type: _follow(_apply(field.type, bindings)),
          fallback: _fallback(field.owner),
        ),
    ];
  }

  // Match CheckedCatalog.resolvePatch. A type parameter is atomic even when
  // its argument happens to be a concrete record.
  AppliedEditorField _contribution(AppliedEditorField field) {
    final owner = field.template.owner;
    final record = published(owner.definition)?.definition.representation;
    final declared = record is skir.RepresentationTemplate_recordWrapper
        ? record.value.fields.where((f) => f.owner == owner).firstOrNull?.type
        : null;
    final type = field.type;
    final nested =
        declared is skir.TypeTemplate_namedWrapper &&
        _canContribute(declared.value.definition);
    return AppliedEditorField(
      template: field.template,
      type: nested && type != null
          ? skir.TypeUse.createNamed(definition: _patchId, arguments: [type])
          : type,
    );
  }

  bool _canContribute(skir.TypeDefinitionId id) {
    if (id == _patchId || id == _rangeId || id == skir.formulaUse.definition) {
      return false;
    }
    final record = published(id)?.definition.representation;
    return record is skir.RepresentationTemplate_recordWrapper &&
        record.value.form == skir.RecordForm.concrete;
  }

  skir.FieldDefault? _fallback(skir.FieldOwner owner) {
    final representation = published(owner.definition)
        ?.definition
        .representation;
    if (representation is! skir.RepresentationTemplate_recordWrapper) {
      return null;
    }
    for (final field in representation.value.fields) {
      if (field.owner == owner) return field.fallback;
    }
    return null;
  }

  /// Resolves a nested value path, using concrete named values when available.
  /// Map rows require an item segment followed by a key or value branch.
  /// Invalid paths or unresolved type applications return null.
  skir.TypeUse? valueTypeAt(
    skir.TypeSelection root,
    skir.ValuePath path, {
    skir.DataValue? value,
  }) => positionAt(root, path, value)?.declared;

  /// Resolve missing fields through the same applied types used to check the path.
  skir.DataValue? effectiveValueAt(
    skir.TypeSelection root,
    skir.ValuePath path,
    skir.DataValue value,
  ) => positionAt(root, path, value)?.value;

  /// [value] with the default of every field that is left out of it, at any
  /// depth. The Realm leaves out what still has its default, while a
  /// presentation reads and shows all of it.
  ///
  /// What a configuration sets for others stays as it is, since what it leaves
  /// out there means that it says nothing about it.
  skir.DataValue withDefaults(skir.DataValue value) =>
      _withDefaults(value, null, 0);

  /// The fields [record] has with what is in effect there: what it stores, and
  /// the default of what it leaves out, see [withDefaults].
  List<skir.FieldValue> fieldsInEffect(skir.AuthoringRecord record) =>
      valueInEffect(record).authoredRecord!.fields.toList(growable: false);

  /// [record] as one value with [fieldsInEffect].
  skir.DataValue valueInEffect(skir.AuthoringRecord record) {
    final payload = skir.DataValue.createRecord(fields: record.fields);
    return switch (completeUse(record.configuration)) {
      final use? => withDefaults(
        skir.DataValue.createNamed(actualType: use, payload: payload),
      ),
      null => payload,
    };
  }

  /// Values keep their identity while others around them change, so each is
  /// completed once.
  final Expando<skir.DataValue> _completed = Expando();

  skir.DataValue _withDefaults(
    skir.DataValue value,
    skir.NamedTypeUse? type,
    int depth,
  ) {
    if (depth >= _maximumCheckedTypeDepth) return value;
    skir.DataValue inside(skir.DataValue value) =>
        _withDefaults(value, null, depth + 1);
    skir.ListItem item(skir.ListItem item) =>
        skir.ListItem(id: item.id, value: inside(item.value));
    switch (value) {
      case skir.DataValue_namedWrapper(value: final named):
        if (named.actualType.isPatch) return value;
        return _completed[value] ??= skir.DataValue.createNamed(
          actualType: named.actualType,
          payload: _withDefaults(named.payload, named.actualType, depth + 1),
        );
      case skir.DataValue_recordWrapper(value: final record):
        final given = {for (final field in record.fields) field.name};
        final starts = type == null
            ? const <String, skir.DataValue>{}
            : {
                for (final field in fields(selectionOfUse(type)))
                  field.template.key: ?startOfContent(field.type),
              };
        skir.DataValue started(skir.FieldValue field) =>
            field.value == skir.DataValue.unfilled
            ? starts[field.name] ?? field.value
            : field.value;
        return skir.DataValue.createRecord(
          fields: [
            for (final field in record.fields)
              skir.FieldValue(name: field.name, value: inside(started(field))),
            if (type != null)
              for (final field in fields(selectionOfUse(type)))
                if (field.fallback case final fallback?
                    when !given.contains(field.template.key))
                  skir.FieldValue(
                    name: field.template.key,
                    value: inside(fallback.value),
                  ),
          ],
        );
      case skir.DataValue_listValueWrapper(value: final list):
        return skir.DataValue.createListValue(
          items: [for (final it in list.items) item(it)],
        );
      case skir.DataValue_setValueWrapper(value: final set):
        return skir.DataValue.createSetValue(
          items: [for (final it in set.items) item(it)],
        );
      case skir.DataValue_mapValueWrapper(value: final map):
        return skir.DataValue.createMapValue(
          rows: [
            for (final row in map.rows)
              skir.MapRow(
                id: row.id,
                key: inside(row.key),
                value: inside(row.value),
              ),
          ],
        );
      default:
        return value;
    }
  }

  /// The position at [path] in a value of [use], [path] empty for the whole
  /// value, or null when it leads nowhere.
  PortablePosition? positionIn(
    skir.TypeUse use,
    skir.ValuePath path,
    skir.DataValue? value,
  ) => switch (use) {
    _ when path.segments.isEmpty => PortablePosition.root(use, value),
    skir.TypeUse_namedWrapper(value: final named) => positionAt(
      selectionOfUse(named),
      path,
      value,
    ),
    _ => null,
  };

  /// The position at [path] below a [root] holding [value], or null when
  /// [path] is empty or leads nowhere.
  PortablePosition? positionAt(
    skir.TypeSelection root,
    skir.ValuePath path,
    skir.DataValue? value,
  ) {
    var selection = root;
    final rootUse = completeUse(root);
    var position = rootUse == null
        ? null
        : PortablePosition.root(skir.TypeUse.wrapNamed(rootUse), value);
    PortablePosition below(skir.TypeUse schema, skir.DataValue? value) =>
        position?.below(schema, value) ?? PortablePosition.root(schema, value);
    var currentValue = value;
    final segments = path.segments.toList(growable: false);
    var index = 0;
    while (index < segments.length) {
      final segment = segments[index];
      switch (segment) {
        case skir.PathSegment_fieldWrapper(:final value):
          final selected = _selectionAtValue(selection, currentValue);
          if (selected == null) return null;
          selection = selected;
          final field = fields(selection)
              .where((candidate) => candidate.template.key == value.name)
              .firstOrNull;
          final type = field?.type;
          if (type == null) return null;
          final stored = _fieldValue(currentValue, value.name);
          final fallback =
              _namedPayload(currentValue) is skir.DataValue_recordWrapper
              ? field?.fallback?.value
              : null;
          currentValue = stored == null ? fallback : _over(stored, fallback, 0);
          position = below(type, currentValue);
          index++;
        case skir.PathSegment_itemWrapper():
          final named = _namedValueUse(position?.declared);
          if (named == null) return null;
          final containing = _selectionForUse(named, currentValue);
          if (containing == null) return null;
          final actual = completeUse(containing);
          if (actual == null) return null;
          final representation = published(actual.definition)
              ?.definition
              .representation;
          final payload = _namedPayload(currentValue);
          final itemId = segment.value.id;
          final skir.TypeUse? type;
          switch (representation) {
            case skir.RepresentationTemplate_sequenceWrapper(:final value):
              type = applyTemplate(value.item, containing);
              currentValue = _collectionItem(payload, itemId);
              index++;
            case skir.RepresentationTemplate_mappingWrapper(:final value):
              if (index + 1 >= segments.length) return null;
              final rowPart = segments[index + 1];
              type = switch (rowPart) {
                skir.PathSegment.mapKey => applyTemplate(value.key, containing),
                skir.PathSegment.mapValue => applyTemplate(
                  value.value,
                  containing,
                ),
                _ => null,
              };
              currentValue = _mapRowValue(payload, itemId, rowPart);
              index += 2;
            default:
              return null;
          }
          if (type == null) return null;
          position = below(type, currentValue);
        case skir.PathSegment.mapKey || skir.PathSegment.mapValue:
          return null;
        default:
          return null;
      }
      if (index < segments.length &&
          segments[index] is skir.PathSegment_fieldWrapper) {
        final named = _namedValueUse(position.declared);
        if (named == null) return null;
        final nested = _selectionForUse(named, currentValue);
        if (nested == null) return null;
        selection = nested;
      }
    }
    return segments.isEmpty ? null : position;
  }

  // Only like records share children. A collection, explicit null or different case replaces the entire value.
  skir.DataValue _over(
    skir.DataValue stored,
    skir.DataValue? lower,
    int depth,
  ) {
    if (depth >= _maximumCheckedTypeDepth ||
        lower is! skir.DataValue_namedWrapper ||
        stored is! skir.DataValue_namedWrapper ||
        stored.value.actualType != lower.value.actualType) {
      return stored;
    }
    final current = stored.value.payload;
    final base = lower.value.payload;
    if (current is! skir.DataValue_recordWrapper ||
        base is! skir.DataValue_recordWrapper) {
      return stored;
    }
    final fields = {
      for (final field in base.value.fields) field.name: field.value,
    };
    for (final field in current.value.fields) {
      fields[field.name] = _over(field.value, fields[field.name], depth + 1);
    }
    return skir.DataValue.createNamed(
      actualType: stored.value.actualType,
      payload: skir.DataValue.createRecord(
        fields: [
          for (final name in fields.keys.toList()..sort())
            skir.FieldValue(name: name, value: fields[name]!),
        ],
      ),
    );
  }

  skir.NamedTypeUse? _namedValueUse(skir.TypeUse? type) {
    var current = type;
    while (current is skir.TypeUse_nullableWrapper) {
      current = current.value.value;
    }
    return switch (current) {
      skir.TypeUse_namedWrapper(:final value) => value,
      _ => null,
    };
  }

  Set<skir.NamedTypeUse> knownApplications(skir.TypeSelection selection) {
    final definition = selected(selection);
    if (definition == null ||
        definition.status != skir.DeclarationStatus.ready) {
      return const {};
    }
    final bindings = _bindings(selection, definition);
    final applications = <skir.NamedTypeUse>{};
    final selectedUse = completeUse(selection);
    if (selectedUse != null) applications.add(selectedUse);
    for (final template in definition.ancestorTemplates) {
      final applied = _applyNamed(template, bindings);
      if (applied != null) applications.add(applied);
    }
    return applications;
  }

  Set<skir.TypeDefinitionId> nominalDefinitions(skir.TypeSelection selection) {
    final definition = selected(selection);
    if (definition == null) return const {};
    return {
      definition.definition.id,
      for (final ancestor in definition.ancestorTemplates) ancestor.definition,
    };
  }

  List<AppliedEndpointBinding> endpointBindings(skir.TypeSelection selection) {
    final definition = selected(selection);
    if (definition == null) return const [];
    final nominal = nominalDefinitions(selection);
    final bindings = _bindings(selection, definition);
    final known = knownApplications(selection);
    final applied = <AppliedEndpointBinding>[
      for (final template in snapshot.endpointBindings)
        if (nominal.contains(template.containingResource.definition) &&
            _bindingMatchesKnownApplication(
              template.containingResource,
              bindings,
              known,
            ))
          AppliedEndpointBinding(
            template: template,
            containingResource: _applyNamed(
              template.containingResource,
              bindings,
            ),
            target: _applyMatch(template.target, bindings),
          ),
    ];
    // A concrete declaration's binding carries its overridden field type.
    // Ancestor bindings at the same occurrence must not widen that contract.
    return applied
        .where(
          (candidate) => !applied.any(
            (other) =>
                other.template.endpoint == candidate.template.endpoint &&
                other.template.relativePath ==
                    candidate.template.relativePath &&
                other.template.containingResource.definition !=
                    candidate.template.containingResource.definition &&
                isNominalSubtype(
                  other.template.containingResource.definition,
                  candidate.template.containingResource.definition,
                ),
          ),
        )
        .toList(growable: false);
  }

  skir.NamedTypeUse? namedUse(skir.TypeUse? type) => _namedValueUse(type);

  skir.TypeUse? collectionItemType(skir.TypeUse? type) {
    final named = _namedValueUse(type);
    if (named == null) return null;
    final representation = published(named.definition)
        ?.definition
        .representation;
    if (representation case skir.RepresentationTemplate_sequenceWrapper(
      :final value,
    )) {
      return applyTemplate(value.item, selectionOfUse(named));
    }
    return null;
  }

  List<skir.ConfigurationRecipe> configuration(skir.TypeSelection selection) {
    final owners = nominalDefinitions(selection);
    return [
      for (final recipe in snapshot.configuration)
        if (owners.contains(recipe.origin.owner)) recipe,
    ];
  }

  skir.RepresentationKind? representationKindAt(
    skir.TypeSelection root,
    skir.ValuePath path, {
    skir.DataValue? value,
  }) {
    if (path.segments.isEmpty) return representationKind(root);
    return _representationKindForUse(valueTypeAt(root, path, value: value));
  }

  skir.TypeSelection beginSelection(skir.TypeDefinitionId definition) {
    final published = this.published(definition);
    if (published == null || published.status != skir.DeclarationStatus.ready) {
      return skir.TypeSelection.defaultInstance;
    }
    return selectionOfDefinition(definition);
  }

  bool isAbstractRecordSelection(skir.TypeSelection selection) {
    final definition = selected(selection)?.definition;
    return definition != null &&
        definition.representation
            is skir.RepresentationTemplate_recordWrapper &&
        !definition.representation.isInstantiable &&
        enumCases(definition.id) == null;
  }

  /// The kinds a value of [expected] can be, with the arguments [expected]
  /// already chose. What it leaves open stays open. A kind without fields is
  /// one too.
  List<skir.TypeSelection> kindSelections(skir.TypeSelection expected) {
    final root = selected(expected)?.definition.id;
    if (root == null) return const [];
    return [
      for (final published in _kinds[root] ??= _kindsBelow(root))
        _choosingLike(published, expected),
    ];
  }

  /// The kinds of each type asked for so far.
  late final Map<skir.TypeDefinitionId, List<skir.PublishedType>> _kinds =
      _base?._kinds ?? {};

  List<skir.PublishedType> _kindsBelow(skir.TypeDefinitionId root) => [
    for (final published in snapshot.types)
      if (published.status == skir.DeclarationStatus.ready &&
          published.definition.representation.isInstantiable &&
          isNominalSubtype(published.definition.id, root))
        published,
  ];

  /// The kinds a creator chooses from for a value declared as [declared]. A type
  /// without kinds is its own only one, also in the presentation of its open
  /// type. Otherwise it is every type the catalog knows for it, so one another
  /// extension adds is a choice too. A kind with type arguments of its own has
  /// those of the value it is [holding], or none while they are still to be
  /// chosen.
  ///
  /// They come in the order a closed type declares them, so what its author
  /// puts first is first here too. An open type says no order, so its kinds come
  /// by name.
  List<skir.NamedTypeUse> kindsOf(
    skir.NamedTypeUse declared, {
    skir.NamedTypeUse? holding,
  }) {
    if (!hasKinds(declared.definition)) return [declared];
    final expected = skir.TypeUse.wrapNamed(declared);
    final declaredKinds = _declaredKinds(declared.definition);
    int place(skir.NamedTypeUse kind) {
      final index = declaredKinds.indexOf(kind.definition);
      return index < 0 ? declaredKinds.length : index;
    }

    return [
      for (final kind in kindSelections(selectionOfUse(declared)))
        if (completeUse(kind) case final complete?) ...[
          if (isReadableAs(skir.TypeUse.wrapNamed(complete), expected))
            complete,
        ] else if (holding != null && kind.definition == holding.definition)
          holding
        else
          skir.NamedTypeUse(definition: kind.definition, arguments: const []),
    ].sorted((one, other) {
      final byPlace = place(one).compareTo(place(other));
      return byPlace != 0
          ? byPlace
          : typeUseName(skir.TypeUse.wrapNamed(one))
                .compareTo(typeUseName(skir.TypeUse.wrapNamed(other)));
    });
  }

  /// The kinds the closed type [id] lists, each followed by those it lists
  /// itself.
  List<skir.TypeDefinitionId> _declaredKinds(skir.TypeDefinitionId id) => [
    for (final kind
        in published(id)?.definition.representation.closedCases ??
            const <skir.NamedTypeTemplate>[]) ...[
      kind.definition,
      ..._declaredKinds(kind.definition),
    ],
  ];

  /// Those of [kindSelections] that are records, as every resource is.
  List<skir.TypeSelection> concreteRecordSelections(
    skir.TypeSelection expected,
  ) => [
    for (final kind in kindSelections(expected))
      if (isRecord(kind.definition)) kind,
  ];

  /// Whether [id] has one value only, such as a Kotlin object.
  bool isUnit(skir.TypeDefinitionId id) =>
      switch (published(id)?.definition.representation) {
        skir.RepresentationTemplate_scalarWrapper(:final value) =>
          value.kind == skir.ScalarKind.unit,
        _ => false,
      };

  bool isRecord(skir.TypeDefinitionId id) =>
      published(id)?.definition.representation
          is skir.RepresentationTemplate_recordWrapper;

  /// [published] with the arguments that make it an [expected], where its
  /// declaration passes one of its own parameters on.
  skir.TypeSelection _choosingLike(
    skir.PublishedType published,
    skir.TypeSelection expected,
  ) {
    final definition = published.definition;
    if (definition.id == expected.definition) return expected;
    final ancestor = published.ancestorTemplates.firstWhereOrNull(
      (ancestor) => ancestor.definition == expected.definition,
    );
    final passedOn = {
      for (final (index, argument)
          in (ancestor?.arguments ?? const <skir.TypeTemplate>[]).indexed)
        if (argument case skir.TypeTemplate_parameterWrapper(:final value))
          value: ?expected.chosenAt(index),
    };
    return skir.TypeSelection(
      definition: definition.id,
      arguments: [
        for (final (index, parameter) in definition.parameters.indexed)
          if (passedOn[parameter.key] case final type? when !parameter.derived)
            skir.ChosenArgument(parameter: index, type: type),
      ],
    );
  }

  TypeArgumentChoice chooseArgument(
    skir.TypeSelection selection,
    int index,
    skir.TypeUse argument,
  ) {
    final published = selected(selection);
    if (published == null || published.status != skir.DeclarationStatus.ready) {
      return const TypeArgumentChoice.rejected(
        "The selected type is unavailable",
      );
    }
    final parameters = published.definition.parameters.toList();
    if (index < 0 || index >= parameters.length) {
      return const TypeArgumentChoice.rejected(
        "The type argument position is invalid",
      );
    }
    if (parameters[index].derived) {
      return const TypeArgumentChoice.rejected(
        "A derived type argument is never chosen",
      );
    }
    final chosen = skir.TypeSelection(
      definition: published.definition.id,
      arguments: [
        for (var position = 0; position < parameters.length; position++)
          if (position == index)
            skir.ChosenArgument(parameter: position, type: argument)
          else if (selection.chosenAt(position) case final existing?)
            skir.ChosenArgument(parameter: position, type: existing),
      ],
    );
    final bindings = _bindings(chosen, published);
    for (var position = 0; position < parameters.length; position++) {
      final chosenArgument = chosen.chosenAt(position);
      if (chosenArgument == null) continue;
      for (final bound in parameters[position].bounds) {
        final expected = _apply(bound, bindings);
        if (expected == null) continue;
        if (!isReadableAs(chosenArgument, expected)) {
          return const TypeArgumentChoice.rejected(
            "The type argument does not satisfy its bound",
          );
        }
      }
    }
    return TypeArgumentChoice.accepted(chosen);
  }

  skir.TypeSelection clearArgument(skir.TypeSelection selection, int index) {
    final published = selected(selection);
    if (published == null) return skir.TypeSelection.defaultInstance;
    final count = published.definition.parameters.length;
    if (index < 0 || index >= count) return selection;
    return skir.TypeSelection(
      definition: published.definition.id,
      arguments: [
        for (var position = 0; position < count; position++)
          if (position != index)
            if (selection.chosenAt(position) case final existing?)
              skir.ChosenArgument(parameter: position, type: existing),
      ],
    );
  }

  /// Whether a resource configured by [selection] fits [match], as the realm
  /// answers it from the creator's choices. A definition fits its nominal
  /// subtypes whatever their arguments; a type fits a complete selection
  /// readable as it, and a pending one through an application its choices
  /// already fix, or is undecided while the definition could still become it:
  /// every argument of the type its choices already fix reads as the expected
  /// one. A fixed argument that does not makes it no.
  ResourceFit fits(skir.TypeSelection selection, skir.ResourceMatch match) {
    switch (match) {
      case skir.ResourceMatch_definitionWrapper(:final value):
        return nominalDefinitions(selection).contains(value)
            ? ResourceFit.yes
            : ResourceFit.no;
      case skir.ResourceMatch_typeWrapper(:final value):
        final expected = skir.TypeUse.wrapNamed(value);
        if (completeUse(selection) case final complete?) {
          return isReadableAs(skir.TypeUse.wrapNamed(complete), expected)
              ? ResourceFit.yes
              : ResourceFit.no;
        }
        if (knownApplications(selection).any(
          (known) => isReadableAs(skir.TypeUse.wrapNamed(known), expected),
        )) {
          return ResourceFit.yes;
        }
        return _couldBecome(selection, value)
            ? ResourceFit.undecided
            : ResourceFit.no;
      default:
        return match == skir.ResourceMatch.anyResource
            ? ResourceFit.yes
            : ResourceFit.no;
    }
  }

  /// Whether choosing the open arguments of [selection] could still make it
  /// read as [expected]: one way its definition reaches [expected]'s fixes no
  /// argument that does not read as the expected one.
  bool _couldBecome(skir.TypeSelection selection, skir.NamedTypeUse expected) {
    final published = selected(selection);
    if (published == null) return false;
    final own = published.definition;
    final bindings = _bindings(selection, published);
    final applications = [
      if (own.id == expected.definition)
        skir.NamedTypeTemplate(
          definition: own.id,
          arguments: [
            for (final parameter in own.parameters)
              skir.TypeTemplate.wrapParameter(parameter.key),
          ],
        ),
      for (final ancestor in published.ancestorTemplates)
        if (ancestor.definition == expected.definition) ancestor,
    ];
    final wanted = expected.arguments.toList(growable: false);
    return applications.any((application) {
      final arguments = application.arguments.toList(growable: false);
      if (arguments.length != wanted.length) return false;
      for (final (index, argument) in arguments.indexed) {
        final fixed = _apply(argument, bindings);
        if (fixed != null && !isReadableAs(fixed, wanted[index])) return false;
      }
      return true;
    });
  }

  /// The match [template] answers while its parameters are unknown: a closed
  /// type is that type, an open one fits its definition's nominal subtypes
  /// whatever their arguments, and a type naming no definition, such as a
  /// bare parameter, fits every resource.
  skir.ResourceMatch widestMatch(skir.ResourceMatchTemplate template) =>
      _applyMatch(template, const {}) ??
      switch (template.definition) {
        final definition? => skir.ResourceMatch.wrapDefinition(definition),
        null => skir.ResourceMatch.anyResource,
      };

  /// Checks nominal readability and nullable widening for valid type uses.
  /// This relation does not prove declaration readiness or argument bounds;
  /// callers admitting external types must use [isReadyApplication] as well.
  bool isReadableAs(skir.TypeUse actual, skir.TypeUse expected) =>
      _isReadableAs(actual, expected, 0);

  /// Whether [type] is the same type whatever arguments its owner is given.
  bool isFixed(skir.TypeTemplate type) => _apply(type, const {}) != null;

  bool isReadyApplication(skir.NamedTypeUse application) =>
      _isReadyApplication(application, 0);

  bool _isReadyApplication(skir.NamedTypeUse application, int depth) {
    if (depth > _maximumCheckedTypeDepth) return false;
    final published = this.published(application.definition);
    // The Realm judges what content decides and nobody asked about here.
    if (published == null &&
        application.definition.typeId is skir.TypeId_contentWrapper) {
      return true;
    }
    if (published == null || published.status != skir.DeclarationStatus.ready) {
      return false;
    }
    final parameters = published.definition.parameters.toList(growable: false);
    final arguments = application.arguments.toList(growable: false);
    if (parameters.length != arguments.length) return false;
    for (final argument in arguments) {
      if (!_isReadyTypeUse(argument, depth + 1)) return false;
    }
    final selection = selectionOfUse(application);
    final bindings = _bindings(selection, published);
    for (var index = 0; index < parameters.length; index++) {
      for (final bound in parameters[index].bounds) {
        final expected = _apply(bound, bindings);
        if (expected == null || !isReadableAs(arguments[index], expected)) {
          return false;
        }
      }
    }
    return true;
  }

  bool _isReadyTypeUse(skir.TypeUse use, int depth) {
    if (depth > _maximumCheckedTypeDepth) return false;
    return switch (use) {
      skir.TypeUse_scalarWrapper(:final value) => _isReadyScalar(value),
      skir.TypeUse_nullableWrapper(:final value) => _isReadyTypeUse(
        value.value,
        depth + 1,
      ),
      skir.TypeUse_namedWrapper(:final value) => _isReadyApplication(
        value,
        depth + 1,
      ),
      skir.TypeUse_functionWrapper(:final value) => value.parts.every(
        (part) => _isReadyTypeUse(part, depth + 1),
      ),
      _ => false,
    };
  }

  bool _isReadyScalar(skir.ScalarKind scalar) {
    if (scalar case skir.ScalarKind_integerWrapper(:final value)) {
      return value.width != skir.IntegerWidth.unknown;
    }
    if (scalar case skir.ScalarKind_floatWrapper(:final value)) {
      return value.width != skir.FloatWidth.unknown;
    }
    return scalar == skir.ScalarKind.unit ||
        scalar == skir.ScalarKind.boolean ||
        scalar == skir.ScalarKind.text ||
        scalar == skir.ScalarKind.bytes ||
        scalar == skir.ScalarKind.decimal ||
        scalar == skir.ScalarKind.timestamp ||
        scalar == skir.ScalarKind.duration ||
        scalar == skir.ScalarKind.type ||
        scalar == skir.ScalarKind.valueLocation;
  }

  bool _isReadableAs(skir.TypeUse given, skir.TypeUse wanted, int depth) {
    if (depth > 64) return false;
    if (given == wanted) return true;
    final actual = _follow(given)!;
    final expected = _follow(wanted)!;
    if (actual == expected) return true;
    if (expected case skir.TypeUse_nullableWrapper(:final value)) {
      final expectedValue = value.value;
      if (actual case skir.TypeUse_nullableWrapper(:final value)) {
        return _isReadableAs(value.value, expectedValue, depth + 1);
      }
      return _isReadableAs(actual, expectedValue, depth + 1);
    }
    if (actual case skir.TypeUse_namedWrapper(:final value)) {
      if (expected case skir.TypeUse_namedWrapper(value: final expectedUse)) {
        final selection = selectionOfUse(value);
        return knownApplications(selection).any(
          (application) =>
              application.definition == expectedUse.definition &&
              application.arguments.length == expectedUse.arguments.length &&
              _argumentsReadableAs(
                application.arguments,
                expectedUse.arguments,
                depth + 1,
              ),
        );
      }
    }
    if ((actual, expected) case (
      skir.TypeUse_functionWrapper(value: final given),
      skir.TypeUse_functionWrapper(value: final wanted),
    )) {
      // A function takes and gives exactly what its type says.
      return given.sameSlots(wanted) &&
          _argumentsReadableAs(given.parts, wanted.parts, depth + 1) &&
          _argumentsReadableAs(wanted.parts, given.parts, depth + 1);
    }
    return false;
  }

  bool _argumentsReadableAs(
    Iterable<skir.TypeUse> actual,
    Iterable<skir.TypeUse> expected,
    int depth,
  ) {
    final actualArguments = actual.toList(growable: false);
    final expectedArguments = expected.toList(growable: false);
    for (var index = 0; index < actualArguments.length; index++) {
      if (!_isReadableAs(
        actualArguments[index],
        expectedArguments[index],
        depth + 1,
      )) {
        return false;
      }
    }
    return true;
  }

  bool matchesNamedTemplate(
    skir.TypeSelection actual,
    skir.NamedTypeTemplate expected,
  ) => _namedPresentationTargetMatches(
    expected,
    actual,
    knownApplications(actual),
  );

  bool _templateMatchesUse(
    skir.NamedTypeTemplate expected,
    skir.NamedTypeUse actual,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) =>
      expected.definition == actual.definition &&
      expected.arguments.length == actual.arguments.length &&
      _templatesMatchUses(expected.arguments, actual.arguments, bindings);

  bool _templatesMatchUses(
    Iterable<skir.TypeTemplate> expected,
    Iterable<skir.TypeUse> actual,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) {
    final expectedList = expected.toList();
    final actualList = actual.toList();
    for (var index = 0; index < expectedList.length; index++) {
      if (!_templateMatches(expectedList[index], actualList[index], bindings)) {
        return false;
      }
    }
    return true;
  }

  bool _partsMatch(
    List<skir.TypeTemplate> expected,
    List<skir.TypeUse> actual,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) {
    if (expected.length != actual.length) return false;
    for (var index = 0; index < expected.length; index++) {
      if (!_templateMatches(expected[index], actual[index], bindings)) {
        return false;
      }
    }
    return true;
  }

  bool _templateMatches(
    skir.TypeTemplate expected,
    skir.TypeUse given,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) => _templateFits(expected, _follow(given)!, bindings);

  bool _templateFits(
    skir.TypeTemplate expected,
    skir.TypeUse actual,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) => switch (expected) {
    skir.TypeTemplate_parameterWrapper(:final value) =>
      bindings[value] == null
          ? (bindings[value] = actual) == actual
          : bindings[value] == actual,
    skir.TypeTemplate_scalarWrapper(:final value) =>
      actual == skir.TypeUse.wrapScalar(value),
    skir.TypeTemplate_nullableWrapper(:final value) =>
      actual is skir.TypeUse_nullableWrapper &&
          _templateMatches(value.value, actual.value.value, bindings),
    skir.TypeTemplate_namedWrapper(:final value) =>
      actual is skir.TypeUse_namedWrapper &&
          (_templateMatchesUse(value, actual.value, bindings) ||
              knownApplications(selectionOfUse(actual.value)).any(
                (application) =>
                    _templateMatchesUse(value, application, bindings),
              )),
    skir.TypeTemplate_functionWrapper(:final value) =>
      actual is skir.TypeUse_functionWrapper &&
          value.sameSlots(actual.value) &&
          _partsMatch(value.parts, actual.value.parts, bindings),
    _ => false,
  };

  /// Whether [actual] is [expected] or declares it among its ancestors.
  /// Unavailable declarations break the chain.
  bool isNominalSubtype(
    skir.TypeDefinitionId actual,
    skir.TypeDefinitionId expected,
  ) {
    if (actual == expected) return true;
    final pending = <skir.TypeDefinitionId>[actual];
    final visited = <skir.TypeDefinitionId>{};
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (!visited.add(current)) continue;
      final published = this.published(current);
      if (published == null ||
          published.status != skir.DeclarationStatus.ready) {
        continue;
      }
      for (final parent in published.ancestorTemplates) {
        if (parent.definition == expected) return true;
        pending.add(parent.definition);
      }
    }
    return false;
  }

  bool _namedTemplateSubsumes(
    skir.NamedTypeTemplate broader,
    skir.NamedTypeTemplate narrower,
  ) => _namedTemplateSubsumesWithBindings(
    broader,
    narrower,
    <skir.ParameterKey, skir.TypeTemplate>{},
  );

  bool _namedTemplateSubsumesWithBindings(
    skir.NamedTypeTemplate broader,
    skir.NamedTypeTemplate narrower,
    Map<skir.ParameterKey, skir.TypeTemplate> bindings,
  ) {
    if (broader.definition != narrower.definition ||
        broader.arguments.length != narrower.arguments.length) {
      return false;
    }
    final broaderArguments = broader.arguments.toList();
    final narrowerArguments = narrower.arguments.toList();
    for (var index = 0; index < broaderArguments.length; index++) {
      if (!_templateSubsumes(
        broaderArguments[index],
        narrowerArguments[index],
        bindings,
      )) {
        return false;
      }
    }
    return true;
  }

  bool _templateSubsumes(
    skir.TypeTemplate broader,
    skir.TypeTemplate narrower,
    Map<skir.ParameterKey, skir.TypeTemplate> bindings,
  ) => switch (broader) {
    skir.TypeTemplate_parameterWrapper(:final value) =>
      bindings[value] == null
          ? (bindings[value] = narrower) == narrower
          : bindings[value] == narrower,
    skir.TypeTemplate_scalarWrapper(:final value) =>
      narrower is skir.TypeTemplate_scalarWrapper && narrower.value == value,
    skir.TypeTemplate_nullableWrapper(:final value) =>
      narrower is skir.TypeTemplate_nullableWrapper &&
          _templateSubsumes(value.value, narrower.value.value, bindings),
    skir.TypeTemplate_namedWrapper(:final value) =>
      narrower is skir.TypeTemplate_namedWrapper &&
          (_namedTemplateSubsumesWithBindings(
                value,
                narrower.value,
                bindings,
              ) ||
              _concreteTemplateReadableAs(narrower.value, value)),
    _ => false,
  };

  bool _concreteTemplateReadableAs(
    skir.NamedTypeTemplate actual,
    skir.NamedTypeTemplate expected,
  ) {
    final actualUse = _concreteTemplateUse(actual);
    final expectedUse = _concreteTemplateUse(expected);
    return actualUse != null &&
        expectedUse != null &&
        isReadableAs(
          skir.TypeUse.wrapNamed(actualUse),
          skir.TypeUse.wrapNamed(expectedUse),
        );
  }

  skir.NamedTypeUse? _concreteTemplateUse(skir.NamedTypeTemplate template) {
    final arguments = <skir.TypeUse>[];
    for (final argument in template.arguments) {
      final applied = switch (argument) {
        skir.TypeTemplate_scalarWrapper(:final value) =>
          skir.TypeUse.wrapScalar(value),
        skir.TypeTemplate_nullableWrapper(:final value) =>
          _concreteTemplateType(value.value, nullable: true),
        skir.TypeTemplate_namedWrapper() => _concreteTemplateType(argument),
        _ => null,
      };
      if (applied == null) return null;
      arguments.add(applied);
    }
    return skir.NamedTypeUse(
      definition: template.definition,
      arguments: arguments,
    );
  }

  skir.TypeUse? _concreteTemplateType(
    skir.TypeTemplate template, {
    bool nullable = false,
  }) {
    final use = switch (template) {
      skir.TypeTemplate_scalarWrapper(:final value) => skir.TypeUse.wrapScalar(
        value,
      ),
      skir.TypeTemplate_namedWrapper(:final value) =>
        switch (_concreteTemplateUse(value)) {
          final named? => skir.TypeUse.wrapNamed(named),
          _ => null,
        },
      skir.TypeTemplate_nullableWrapper(:final value) => _concreteTemplateType(
        value.value,
        nullable: true,
      ),
      skir.TypeTemplate_functionWrapper(:final value) => value.toUse(
        _concreteTemplateType,
      ),
      _ => null,
    };
    if (use == null || !nullable) return use;
    return skir.TypeUse.wrapNullable(skir.NullableTypeUse(value: use));
  }

  skir.RepresentationKind? representationKind(skir.TypeSelection selection) =>
      _representationKind(selected(selection)?.definition);

  skir.RepresentationKind? _representationKindForUse(skir.TypeUse? use) {
    var current = use;
    while (current is skir.TypeUse_nullableWrapper) {
      current = current.value.value;
    }
    return switch (current) {
      skir.TypeUse_scalarWrapper(:final value) => _scalarRepresentation(value),
      skir.TypeUse_namedWrapper(:final value) => _representationKind(
        published(value.definition)?.definition,
      ),
      skir.TypeUse_functionWrapper() => _representationKindForUse(
        current.storedUse,
      ),
      _ => null,
    };
  }

  /// The case names of the enum [id] in declaration order, or null when it is
  /// not an enum.
  List<String>? enumCases(skir.TypeDefinitionId id) =>
      published(id)?.definition
          .enumCases((caseId) => published(caseId)?.definition);

  /// What a creator reads for the case [name] of the enum [id].
  String enumCaseLabel(skir.TypeDefinitionId id, String name) =>
      published(id)?.definition.representation.givenCaseName(id.member(name)) ??
      name.sentenceCase();

  skir.RepresentationKind? _representationKind(
    skir.TypeDefinition? definition,
  ) => definition != null && enumCases(definition.id) != null
      ? skir.RepresentationKind.enumeration
      : switch (definition?.representation) {
          skir.RepresentationTemplate_scalarWrapper(:final value) =>
            switch (value.kind) {
              final kind => _scalarRepresentation(kind),
            },
          skir.RepresentationTemplate_recordWrapper() =>
            skir.RepresentationKind.record,
          skir.RepresentationTemplate_sequenceWrapper(:final value) =>
            value.kind == skir.CollectionKind.list
                ? skir.RepresentationKind.list
                : skir.RepresentationKind.set_,
          skir.RepresentationTemplate_mappingWrapper() =>
            skir.RepresentationKind.map,
          skir.RepresentationTemplate_linkWrapper() =>
            skir.RepresentationKind.link,
          _ => null,
        };

  skir.RepresentationKind? _scalarRepresentation(skir.ScalarKind kind) =>
      switch (kind) {
        skir.ScalarKind.unit => skir.RepresentationKind.unit,
        skir.ScalarKind.boolean => skir.RepresentationKind.boolean,
        skir.ScalarKind.text => skir.RepresentationKind.text,
        skir.ScalarKind.bytes => skir.RepresentationKind.bytes,
        skir.ScalarKind_integerWrapper() => skir.RepresentationKind.integer,
        skir.ScalarKind_floatWrapper() => skir.RepresentationKind.float,
        skir.ScalarKind.decimal => skir.RepresentationKind.decimal,
        skir.ScalarKind.timestamp => skir.RepresentationKind.timestamp,
        skir.ScalarKind.duration => skir.RepresentationKind.duration,
        skir.ScalarKind.type => skir.RepresentationKind.type,
        _ => null,
      };

  bool _bindingMatchesKnownApplication(
    skir.NamedTypeTemplate template,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
    Set<skir.NamedTypeUse> known,
  ) {
    final applied = _applyNamed(template, bindings);
    if (applied != null) return known.contains(applied);
    return true;
  }

  Map<skir.ParameterKey, skir.TypeUse> _bindings(
    skir.TypeSelection selection,
    skir.PublishedType definition,
  ) {
    final result = <skir.ParameterKey, skir.TypeUse>{};
    final parameters = definition.definition.parameters.toList();
    for (var index = 0; index < parameters.length; index++) {
      if (selection.chosenAt(index) case final value?) {
        result[parameters[index].key] = value;
      }
    }
    for (final ancestor in definition.ancestorTemplates) {
      final applied = _applyNamed(ancestor, result);
      if (applied == null) continue;
      final publishedAncestor = published(applied.definition);
      if (publishedAncestor == null) continue;
      final ancestorParameters = publishedAncestor.definition.parameters
          .toList();
      final ancestorArguments = applied.arguments.toList();
      for (
        var index = 0;
        index < ancestorParameters.length && index < ancestorArguments.length;
        index++
      ) {
        result[ancestorParameters[index].key] = ancestorArguments[index];
      }
    }
    return result;
  }

  skir.TypeUse? _apply(
    skir.TypeTemplate template,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) => switch (template) {
    skir.TypeTemplate_parameterWrapper(:final value) => bindings[value],
    skir.TypeTemplate_namedWrapper(:final value) => switch (_applyNamed(
      value,
      bindings,
    )) {
      final applied? => skir.TypeUse.wrapNamed(applied),
      null => null,
    },
    skir.TypeTemplate_nullableWrapper(:final value) => switch (_apply(
      value.value,
      bindings,
    )) {
      final applied? => skir.TypeUse.createNullable(value: applied),
      null => null,
    },
    skir.TypeTemplate_scalarWrapper(:final value) => skir.TypeUse.wrapScalar(
      value,
    ),
    skir.TypeTemplate_functionWrapper(:final value) => value.toUse(
      (part) => _apply(part, bindings),
    ),
    _ => null,
  };

  skir.ResourceMatch? _applyMatch(
    skir.ResourceMatchTemplate template,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) => switch (template) {
    skir.ResourceMatchTemplate_typeWrapper(:final value) => switch (_apply(
      value,
      bindings,
    )) {
      skir.TypeUse_namedWrapper(:final value) => skir.ResourceMatch.wrapType(
        value,
      ),
      _ => null,
    },
    skir.ResourceMatchTemplate_definitionWrapper(:final value) =>
      skir.ResourceMatch.wrapDefinition(value),
    _ when template == skir.ResourceMatchTemplate.anyResource =>
      skir.ResourceMatch.anyResource,
    _ => null,
  };

  skir.NamedTypeUse? _applyNamed(
    skir.NamedTypeTemplate template,
    Map<skir.ParameterKey, skir.TypeUse> bindings,
  ) {
    final arguments = <skir.TypeUse>[];
    for (final argument in template.arguments) {
      final applied = _apply(argument, bindings);
      if (applied == null) return null;
      arguments.add(applied);
    }
    return skir.NamedTypeUse(
      definition: template.definition,
      arguments: arguments,
    );
  }
}

const _maximumCheckedTypeDepth = 512;

/// Whether a type argument choice was admitted into the pending selection.
@freezed
sealed class TypeArgumentChoice with _$TypeArgumentChoice {
  const factory TypeArgumentChoice.accepted(skir.TypeSelection selection) =
      TypeArgumentAccepted;
  const factory TypeArgumentChoice.rejected(String message) =
      TypeArgumentRejected;
}
