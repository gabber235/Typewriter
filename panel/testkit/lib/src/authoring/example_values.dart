import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/example_realm.dart";

/// One kind of a value that comes in several, by the name a person chooses it
/// by, such as `ExampleKind("Food", {"nutrition": 4})`.
final class ExampleKind {
  const ExampleKind(this.name, [this.value]);

  final String name;
  final Object? value;
}

/// A formula in the place of a plain value.
final class ExampleFormula {
  const ExampleFormula(this.source);

  final String source;
}

/// Something new in the town of [ExampleRealm]: a resource of the type called
/// [type] on [page], holding [fields] written in plain Dart.
///
/// Whatever the fields leave out starts as the Realm starts it.
final class ExampleResource {
  const ExampleResource(
    this.type,
    this.name, {
    this.page = "Sequence: The keeper's request",
    this.fields = const {},
  });

  final String type;
  final String name;

  /// The page it stands on, by its name in [ExampleRealm.named].
  final String page;
  final Map<String, Object?> fields;

  skir.ResourceId get id => skir.ResourceId(value: "example:$name");
}

/// [ExampleRealm.document] with [added] in it.
AuthoringDocument exampleRealmWith(Iterable<ExampleResource> added) {
  final catalog = ExampleRealm.catalog;
  final edit = AuthoringEdit.fromDocument(ExampleRealm.document);
  for (final (index, it) in added.indexed) {
    final definition = ExampleRealm.starts.keys.firstWhere(
      (id) => catalog.typeDefinitionName(id) == it.type,
      orElse: () => throw StateError("No type is called ${it.type}"),
    );
    final selection = selectionOfDefinition(definition);
    edit.create(
      it.id,
      skir.AuthoringRecord(
        types: const [],
        configuration: selection,
        fields: catalog
            ._exampleFields(selection, {
              "name": it.name,
              "placement": {
                "x": 2 + 5 * (index % 4),
                "y": 8 + 3 * (index ~/ 4),
                "width": 4,
              },
              ...it.fields,
            })
            .where((field) => field.name != "page"),
      ),
    );
    _putOn(edit, it.id, it.page);
  }
  return edit.toDocument();
}

void _putOn(AuthoringEdit edit, skir.ResourceId resource, String page) {
  final path = skir.ValuePath(
    segments: [skir.PathSegment.createField(name: "page")],
  );
  final target = ExampleRealm.named.firstWhere((it) => it.$1 == page).$2;
  final endpoint = edit.catalog!
      .endpointBindings(edit.resource(resource)!.configuration)
      .firstWhere(
        (it) => switch (it.template.relativePath.segments.singleOrNull) {
          skir.FieldPatternSegment_fieldWrapper(:final value) =>
            value.name == "page",
          _ => false,
        },
      )
      .template
      .endpoint;
  edit.connect(
    skir.LinkOccurrence(
      id: skir.LinkOccurrenceId(
        endpoint: endpoint,
        location: skir.ValueLocation(resource: resource, path: path),
      ),
      source: resource,
      target: skir.LinkTarget(resource: target, opposite: null),
    ),
    target,
  );
}

extension on CheckedEditorCatalog {
  List<skir.FieldValue> _exampleFields(
    skir.TypeSelection selection,
    Map<String, Object?> given,
  ) {
    final starts = {
      for (final field
          in ExampleRealm.starts[selection.definition] ??
              const <skir.FieldValue>[])
        field.name: field.value,
    };
    final fields = this.fields(selection);
    final unknown = given.keys.toSet().difference({
      for (final field in fields) field.template.key,
    });
    if (unknown.isNotEmpty) {
      throw StateError(
        "${typeDefinitionName(selection.definition)} has no ${unknown.join(", ")}",
      );
    }
    return [
      for (final field in fields)
        skir.FieldValue(
          name: field.template.key,
          value: given.containsKey(field.template.key)
              ? example(field.type!, given[field.template.key])
              : starts[field.template.key] ??
                    field.fallback?.value ??
                    skir.DataValue.unfilled,
        ),
    ];
  }

  /// [given] as a value of [type].
  skir.DataValue example(skir.TypeUse type, Object? given) {
    if (given is skir.DataValue) return given;
    if (given == null) return skir.DataValue.null_;
    if (type case skir.TypeUse_nullableWrapper(:final value)) {
      return example(value.value, given);
    }
    if (type case skir.TypeUse_scalarWrapper(:final value)) {
      return _scalar(value, given);
    }
    final use = namedUse(type);
    if (use == null) throw StateError("No example value for $type");
    if (use.definition == skir.varDefinition) {
      final formula = given is ExampleFormula;
      return skir.DataValue.createNamed(
        actualType: skir.NamedTypeUse(
          definition: formula ? skir.varComputedCase : skir.varValueCase,
          arguments: use.arguments,
        ),
        payload: formula
            ? _record({
                "formula": example(skir.TypeUse.wrapNamed(skir.formulaUse), {
                  "source": given.source,
                  "references": const <Object?>[],
                }),
              })
            : _record({"value": example(use.arguments.first, given)}),
      );
    }
    if (given is ExampleKind) {
      final kind = _kindOf(use, given.name);
      return example(
        skir.TypeUse.wrapNamed(
          skir.NamedTypeUse(definition: kind, arguments: use.arguments),
        ),
        given.value ?? const <String, Object?>{},
      );
    }
    final representation = published(use.definition)!.definition.representation;
    final selection = selectionOfUse(use);
    return skir.DataValue.createNamed(
      actualType: use,
      payload: switch (representation) {
        skir.RepresentationTemplate_scalarWrapper(:final value) => _scalar(
          value.kind,
          given,
        ),
        skir.RepresentationTemplate_recordWrapper() =>
          skir.DataValue.createRecord(
            fields: _exampleFields(selection, given as Map<String, Object?>),
          ),
        skir.RepresentationTemplate_sequenceWrapper(:final value) => () {
          final item = applyTemplate(value.item, selection)!;
          final items = [
            for (final (index, it) in (given as List<Object?>).indexed)
              skir.ListItem(
                id: skir.ItemId(value: "item:$index"),
                value: example(item, it),
              ),
          ];
          return value.kind == skir.CollectionKind.list
              ? skir.DataValue.createListValue(items: items)
              : skir.DataValue.createSetValue(items: items);
        }(),
        skir.RepresentationTemplate_mappingWrapper(:final value) =>
          skir.DataValue.createMapValue(
            rows: [
              for (final (index, MapEntry(:key, value: held))
                  in (given as Map<Object, Object?>).entries.indexed)
                skir.MapRow(
                  id: skir.ItemId(value: "row:$index"),
                  key: example(applyTemplate(value.key, selection)!, key),
                  value: example(applyTemplate(value.value, selection)!, held),
                ),
            ],
          ),
        _ => throw StateError("No example value for ${typeUseName(type)}"),
      },
    );
  }

  skir.TypeDefinitionId _kindOf(skir.NamedTypeUse open, String name) => snapshot
      .types
      .map((it) => it.definition.id)
      .firstWhere(
        (id) =>
            typeDefinitionName(id) == name &&
            id != open.definition &&
            isNominalSubtype(id, open.definition),
        orElse: () => throw StateError(
          "${typeDefinitionName(open.definition)} has no kind $name",
        ),
      );

  skir.DataValue _scalar(skir.ScalarKind kind, Object given) => switch (kind) {
    skir.ScalarKind.unit => skir.DataValue.unit,
    skir.ScalarKind.boolean => skir.DataValue.wrapBoolean(given as bool),
    skir.ScalarKind.text => skir.DataValue.wrapStringValue(given as String),
    skir.ScalarKind_integerWrapper() => skir.DataValue.wrapInteger("$given"),
    skir.ScalarKind_floatWrapper() => skir.DataValue.wrapFloat(
      (given as num).toDouble(),
    ),
    skir.ScalarKind.decimal => skir.DataValue.wrapDecimal("$given"),
    skir.ScalarKind.timestamp => skir.DataValue.wrapTimestamp(
      given as DateTime,
    ),
    skir.ScalarKind.duration => skir.DataValue.createDuration(
      value: skir.Duration(milliseconds: (given as Duration).inMilliseconds),
    ),
    _ => throw StateError("No example value for $kind"),
  };
}

skir.DataValue _record(Map<String, skir.DataValue> fields) =>
    skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    );
