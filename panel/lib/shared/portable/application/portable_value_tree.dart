import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "portable_value_tree.freezed.dart";

@freezed
sealed class PortablePathResult<T> with _$PortablePathResult<T> {
  const factory PortablePathResult.value(T value) = PortablePathValue<T>;
  const factory PortablePathResult.unavailable(String message) =
      PortablePathUnavailable<T>;
}

/// Traverses authored paths through named wrappers without removing their type
/// identity from returned leaves. Replacements preserve wrappers on ancestor
/// values, but replace the entire value at the selected leaf.
///
/// Item segments address stable IDs rather than positions. A map row requires a
/// following key or value segment because the row itself is not a DataValue.
extension PortableValueTree on skir.DataValue {
  skir.DataValue get authoredPayload {
    var current = this;
    while (current is skir.DataValue_namedWrapper) {
      current = current.value.payload;
    }
    return current;
  }

  skir.NamedTypeUse? get authoredActualType => switch (this) {
    skir.DataValue_namedWrapper(:final value) => value.actualType,
    _ => null,
  };

  skir.DataValue withAuthoredPayload(skir.DataValue payload) {
    if (this case skir.DataValue_namedWrapper(:final value)) {
      return skir.DataValue.createNamed(
        actualType: value.actualType,
        payload: value.payload.withAuthoredPayload(payload),
      );
    }
    return payload;
  }

  String? get authoredString => switch (authoredPayload) {
    skir.DataValue_stringValueWrapper(:final value) => value,
    _ => null,
  };

  BigInt? get authoredInteger => switch (authoredPayload) {
    skir.DataValue_integerWrapper(:final value) => BigInt.tryParse(value),
    _ => null,
  };

  skir.RecordPayload? get authoredRecord => switch (authoredPayload) {
    skir.DataValue_recordWrapper(:final value) => value,
    _ => null,
  };

  Iterable<skir.ListItem>? get authoredItems => switch (authoredPayload) {
    skir.DataValue_listValueWrapper(:final value) => value.items,
    skir.DataValue_setValueWrapper(:final value) => value.items,
    _ => null,
  };

  skir.LinkValue? get authoredLink => switch (authoredPayload) {
    skir.DataValue_linkWrapper(:final value) => value,
    _ => null,
  };

  skir.DataValue? authoredField(String name) {
    final record = authoredRecord;
    if (record == null) return null;
    return record.fields
        .where((field) => field.name == name)
        .firstOrNull
        ?.value;
  }

  PortablePathResult<skir.DataValue> readAt(skir.ValuePath path) =>
      _readPath(path, lexicalEntries: false);

  /// Reads structural expression entries while retaining authored map row paths.
  PortablePathResult<skir.DataValue> readExpressionAt(skir.ValuePath path) =>
      _readPath(path, lexicalEntries: true);

  PortablePathResult<skir.DataValue> _readPath(
    skir.ValuePath path, {
    required bool lexicalEntries,
  }) {
    Object current = this;
    for (final segment in path.segments) {
      final unwrapped = _unwrapForPath(current);
      if (unwrapped case PortablePathUnavailable<Object>()) {
        return PortablePathUnavailable(unwrapped.message);
      }
      current = (unwrapped as PortablePathValue<Object>).value;
      final selected = lexicalEntries && current is skir.DataValue_recordWrapper
          ? switch (segment) {
              skir.PathSegment.mapKey => skir.PathSegment.createField(
                name: "key",
              ),
              skir.PathSegment.mapValue => skir.PathSegment.createField(
                name: "value",
              ),
              final original => original,
            }
          : segment;
      final next = _readSegment(current, selected);
      if (next case PortablePathUnavailable<Object>()) {
        return PortablePathUnavailable(next.message);
      }
      current = (next as PortablePathValue<Object>).value;
    }
    if (current is skir.DataValue) return PortablePathValue(current);
    return const PortablePathUnavailable("The path ends at a map row");
  }

  PortablePathResult<skir.DataValue> replaceAt(
    skir.ValuePath path,
    skir.DataValue replacement,
  ) => _replaceValue(this, path.segments.toList(), 0, replacement);
}

/// Adapts record fields to value paths. A direct field replacement may add a
/// missing root field; nested replacements require existing parents.
extension PortableRecordTree on skir.AuthoringRecord {
  /// Only missing paths need a catalog lookup. Explicit null and unfinished input are present.
  PortablePathResult<skir.DataValue> effectiveAt(
    skir.ValuePath path,
    CheckedEditorCatalog? catalog,
  ) {
    final stored = readAt(path);
    if (catalog == null) return stored;
    if (stored case PortablePathValue(:final value)
        when value.authoredRecord == null) {
      return stored;
    }
    final value = catalog.effectiveValueAt(
      configuration,
      path,
      skir.DataValue.createRecord(fields: fields),
    );
    return value == null ? stored : PortablePathValue(value);
  }

  /// An empty parent is redundant only when the same record case is still supplied below it.
  skir.AuthoringRecord pruneParents(
    skir.ValuePath path,
    CheckedEditorCatalog? catalog,
  ) {
    var record = this;
    if (catalog == null) return record;
    for (var length = path.segments.length - 1; length > 0; length--) {
      final parent = skir.ValuePath(segments: path.segments.take(length));
      if (parent.segments.last is! skir.PathSegment_fieldWrapper) break;
      final current = record.readAt(parent);
      if (current is! PortablePathValue<skir.DataValue> ||
          current.value.authoredRecord?.fields.isEmpty != true) {
        break;
      }
      final pruned = record.unsetAt(parent);
      if (pruned is! PortablePathValue<skir.AuthoringRecord>) break;
      if (current.value.authoredActualType?.isPatch == true && length > 1) {
        final outer = record.readAt(
          skir.ValuePath(segments: path.segments.take(length - 1)),
        );
        if (outer is PortablePathValue<skir.DataValue> &&
            outer.value.authoredActualType?.isPatch == true) {
          record = pruned.value;
          continue;
        }
      }
      final lower = pruned.value.effectiveAt(parent, catalog);
      if (lower is! PortablePathValue<skir.DataValue> ||
          lower.value.authoredRecord == null ||
          lower.value.authoredActualType != current.value.authoredActualType) {
        break;
      }
      record = pruned.value;
    }
    return record;
  }

  skir.DataValue? authoredField(String name) =>
      fields.where((field) => field.name == name).firstOrNull?.value;

  PortablePathResult<skir.DataValue> readAt(skir.ValuePath path) {
    final segments = path.segments.toList(growable: false);
    if (segments.isEmpty) {
      return const PortablePathUnavailable("A record path requires a field");
    }
    final first = segments.first;
    final fieldName = switch (first) {
      skir.PathSegment_fieldWrapper(:final value) => value.name,
      _ => null,
    };
    if (fieldName == null) {
      return const PortablePathUnavailable(
        "A record path must begin with a field",
      );
    }
    final field = fields.where((field) => field.name == fieldName).firstOrNull;
    if (field == null) {
      return PortablePathUnavailable("The record field $fieldName is absent");
    }
    if (segments.length == 1) return PortablePathValue(field.value);
    return field.value.readAt(skir.ValuePath(segments: segments.skip(1)));
  }

  PortablePathResult<skir.AuthoringRecord> replaceAt(
    skir.ValuePath path,
    skir.DataValue replacement,
  ) => _editAt(path, replacement);

  PortablePathResult<skir.AuthoringRecord> unsetAt(skir.ValuePath path) =>
      _editAt(path, null);

  PortablePathResult<skir.AuthoringRecord> _editAt(
    skir.ValuePath path,
    skir.DataValue? replacement,
  ) {
    final segments = path.segments.toList(growable: false);
    if (segments.firstOrNull is! skir.PathSegment_fieldWrapper) {
      return const PortablePathUnavailable(
        "A record path must begin with a field",
      );
    }
    final result = _replaceValue(
      skir.DataValue.createRecord(fields: fields),
      segments,
      0,
      replacement,
    );
    return switch (result) {
      PortablePathValue(value: skir.DataValue_recordWrapper(:final value)) =>
        PortablePathValue(
          skir.AuthoringRecord(
            configuration: configuration,
            types: types,
            fields: value.fields,
          ),
        ),
      PortablePathUnavailable(:final message) => PortablePathUnavailable(
        message,
      ),
      _ => const PortablePathUnavailable("Expected a record"),
    };
  }

  PortablePathResult<List<skir.ValuePath>> duplicateCollectionRows() {
    final duplicates = <skir.ValuePath>[];
    for (final field in fields) {
      final result = field.value.duplicateCollectionRows(
        skir.ValuePath(
          segments: [skir.PathSegment.createField(name: field.name)],
        ),
      );
      switch (result) {
        case PortablePathValue(:final value):
          duplicates.addAll(value);
        case PortablePathUnavailable(:final message):
          return PortablePathUnavailable(message);
      }
    }
    return PortablePathValue(duplicates);
  }
}

/// Expands owner relative field patterns over an authored value with Realm's
/// semantics (`CapturedAuthoringReads.expand`), so local rule feedback and
/// saved checks address the same locations.
extension PortablePatternExpansion on skir.DataValue {
  /// Locations [pattern] reaches from [owner], where this value sits.
  ///
  /// A field step yields the field location unless the parent value is null
  /// (a named null included), even when the field is absent or unfilled. The
  /// `items` step yields list and set items and, for a map, each row's key then
  /// value; `keys` and `values` yield map row keys or values. A wildcard over
  /// anything else, including an absent, unfilled or null value, yields
  /// nothing. Locations keep expansion order.
  List<skir.ValueLocation> expandPattern(
    skir.ValueLocation owner,
    skir.RelativeFieldPattern pattern,
  ) {
    var reached = <(skir.ValuePath, skir.DataValue?)>[(owner.path, this)];
    for (final segment in pattern.segments) {
      reached = [
        for (final (path, value) in reached)
          ..._expandPatternStep(path, value?.authoredPayload, segment),
      ];
    }
    return [
      for (final (path, _) in reached)
        skir.ValueLocation(resource: owner.resource, path: path),
    ];
  }
}

List<(skir.ValuePath, skir.DataValue?)> _expandPatternStep(
  skir.ValuePath path,
  skir.DataValue? payload,
  skir.FieldPatternSegment segment,
) {
  skir.ValuePath item(skir.ItemId id, [skir.PathSegment? branch]) =>
      skir.ValuePath(
        segments: [
          ...path.segments,
          skir.PathSegment.createItem(id: id),
          ?branch,
        ],
      );
  final rows = switch (payload) {
    skir.DataValue_mapValueWrapper(:final value) => value.rows,
    _ => const <skir.MapRow>[],
  };
  return switch (segment) {
    skir.FieldPatternSegment_fieldWrapper(:final value) =>
      payload == skir.DataValue.null_
          ? const []
          : [(path.field(value.name), payload?.authoredField(value.name))],
    skir.FieldPatternSegment.items => [
      for (final entry in payload?.authoredItems ?? const <skir.ListItem>[])
        (item(entry.id), entry.value),
      for (final row in rows) ...[
        (item(row.id, skir.PathSegment.mapKey), row.key),
        (item(row.id, skir.PathSegment.mapValue), row.value),
      ],
    ],
    skir.FieldPatternSegment.keys => [
      for (final row in rows) (item(row.id, skir.PathSegment.mapKey), row.key),
    ],
    skir.FieldPatternSegment.values => [
      for (final row in rows)
        (item(row.id, skir.PathSegment.mapValue), row.value),
    ],
    _ => const [],
  };
}

PortablePathResult<Object> _unwrapForPath(Object value) {
  var current = value;
  var depth = 0;
  while (current is skir.DataValue_namedWrapper) {
    depth++;
    if (depth > _maximumAuthoredValueDepth) {
      return const PortablePathUnavailable(
        "The authored value exceeded its depth limit",
      );
    }
    current = current.value.payload;
  }
  return PortablePathValue(current);
}

PortablePathResult<Object> _readSegment(
  Object current,
  skir.PathSegment segment,
) => switch (segment) {
  skir.PathSegment_fieldWrapper(:final value) => _readField(
    current,
    value.name,
  ),
  skir.PathSegment_itemWrapper(:final value) => _readItem(current, value.id),
  _ when segment == skir.PathSegment.mapKey =>
    current is skir.MapRow
        ? PortablePathValue(current.key)
        : const PortablePathUnavailable("A map key requires a map row"),
  _ when segment == skir.PathSegment.mapValue =>
    current is skir.MapRow
        ? PortablePathValue(current.value)
        : const PortablePathUnavailable("A map value requires a map row"),
  _ => const PortablePathUnavailable("The path contains an unknown segment"),
};

PortablePathResult<Object> _readField(Object current, String name) {
  if (current case skir.DataValue_recordWrapper(:final value)) {
    for (final field in value.fields) {
      if (field.name == name) return PortablePathValue(field.value);
    }
    return PortablePathUnavailable("The record field $name is absent");
  }
  return const PortablePathUnavailable("A field requires a record value");
}

PortablePathResult<Object> _readItem(Object current, skir.ItemId id) {
  final items = switch (current) {
    skir.DataValue_listValueWrapper(:final value) => value.items,
    skir.DataValue_setValueWrapper(:final value) => value.items,
    _ => null,
  };
  if (items != null) {
    for (final item in items) {
      if (item.id == id) return PortablePathValue(item.value);
    }
    return PortablePathUnavailable("The collection item ${id.value} is absent");
  }
  if (current case skir.DataValue_mapValueWrapper(:final value)) {
    for (final row in value.rows) {
      if (row.id == id) return PortablePathValue(row);
    }
    return PortablePathUnavailable("The map row ${id.value} is absent");
  }
  return const PortablePathUnavailable("An item requires a collection value");
}

PortablePathResult<skir.DataValue> _replaceValue(
  skir.DataValue current,
  List<skir.PathSegment> segments,
  int offset,
  skir.DataValue? replacement,
) {
  if (offset > _maximumAuthoredValueDepth) {
    return const PortablePathUnavailable(
      "The authored value exceeded its depth limit",
    );
  }
  if (offset == segments.length) {
    return replacement == null
        ? const PortablePathUnavailable("Only a record field can be unset")
        : PortablePathValue(replacement);
  }
  if (current is skir.DataValue_namedWrapper) {
    final wrappers = <skir.NamedTypeUse>[];
    skir.DataValue payload = current;
    while (payload is skir.DataValue_namedWrapper) {
      if (wrappers.length >= _maximumAuthoredValueDepth) {
        return const PortablePathUnavailable(
          "The authored value exceeded its depth limit",
        );
      }
      wrappers.add(payload.value.actualType);
      payload = payload.value.payload;
    }
    final nested = _replaceValue(payload, segments, offset, replacement);
    if (nested case PortablePathUnavailable(:final message)) {
      return PortablePathUnavailable(message);
    }
    var rebuilt = (nested as PortablePathValue<skir.DataValue>).value;
    for (final actualType in wrappers.reversed) {
      rebuilt = skir.DataValue.createNamed(
        actualType: actualType,
        payload: rebuilt,
      );
    }
    return PortablePathValue(rebuilt);
  }
  final segment = segments[offset];
  return switch (segment) {
    skir.PathSegment_fieldWrapper(:final value) => _replaceField(
      current,
      value.name,
      segments,
      offset,
      replacement,
    ),
    skir.PathSegment_itemWrapper(:final value) => _replaceItem(
      current,
      value.id,
      segments,
      offset,
      replacement,
    ),
    _ => const PortablePathUnavailable(
      "A map key or value must follow a map row item",
    ),
  };
}

const _maximumAuthoredValueDepth = 512;

PortablePathResult<skir.DataValue> _replaceField(
  skir.DataValue current,
  String name,
  List<skir.PathSegment> segments,
  int offset,
  skir.DataValue? replacement,
) {
  if (current case skir.DataValue_recordWrapper(:final value)) {
    final fields = List<skir.FieldValue>.of(value.fields);
    final index = fields.indexWhere((field) => field.name == name);
    if (offset + 1 == segments.length) {
      if (replacement == null) {
        if (index >= 0) fields.removeAt(index);
      } else {
        final field = skir.FieldValue(name: name, value: replacement);
        if (index < 0) {
          fields
            ..add(field)
            ..sort((a, b) => a.name.compareTo(b.name));
        } else {
          fields[index] = field;
        }
      }
      return PortablePathValue(skir.DataValue.createRecord(fields: fields));
    }
    if (index < 0) {
      return PortablePathUnavailable(
        "The parent field $name needs initialization",
      );
    }
    final nested = _replaceValue(
      fields[index].value,
      segments,
      offset + 1,
      replacement,
    );
    return switch (nested) {
      PortablePathValue(:final value) => PortablePathValue(
        skir.DataValue.createRecord(
          fields: List.generate(
            fields.length,
            (fieldIndex) => fieldIndex == index
                ? skir.FieldValue(name: name, value: value)
                : fields[fieldIndex],
          ),
        ),
      ),
      PortablePathUnavailable(:final message) => PortablePathUnavailable(
        message,
      ),
    };
  } else {
    return const PortablePathUnavailable("A field requires a record value");
  }
}

PortablePathResult<skir.DataValue> _replaceItem(
  skir.DataValue current,
  skir.ItemId id,
  List<skir.PathSegment> segments,
  int offset,
  skir.DataValue? replacement,
) {
  if (current case skir.DataValue_listValueWrapper(:final value)) {
    return _replaceListItem(
      value,
      id,
      segments,
      offset,
      replacement,
      skir.DataValue.createListValue,
    );
  }
  if (current case skir.DataValue_setValueWrapper(:final value)) {
    return _replaceListItem(
      value,
      id,
      segments,
      offset,
      replacement,
      skir.DataValue.createSetValue,
    );
  }
  if (current case skir.DataValue_mapValueWrapper(:final value)) {
    final rows = value.rows.toList();
    final index = rows.indexWhere((row) => row.id == id);
    if (index < 0) {
      return PortablePathUnavailable("The map row ${id.value} is absent");
    }
    if (offset + 1 >= segments.length) {
      return const PortablePathUnavailable("A map row is not a value");
    }
    final branch = segments[offset + 1];
    final row = rows[index];
    final source = branch == skir.PathSegment.mapKey
        ? row.key
        : branch == skir.PathSegment.mapValue
        ? row.value
        : null;
    if (source == null) {
      return const PortablePathUnavailable(
        "A map row item requires a key or value segment",
      );
    }
    final nested = _replaceValue(source, segments, offset + 2, replacement);
    if (nested case PortablePathUnavailable(:final message)) {
      return PortablePathUnavailable(message);
    }
    final next = (nested as PortablePathValue<skir.DataValue>).value;
    rows[index] = skir.MapRow(
      id: row.id,
      key: branch == skir.PathSegment.mapKey ? next : row.key,
      value: branch == skir.PathSegment.mapValue ? next : row.value,
    );
    return PortablePathValue(skir.DataValue.createMapValue(rows: rows));
  }
  return const PortablePathUnavailable("An item requires a collection value");
}

PortablePathResult<skir.DataValue> _replaceListItem(
  skir.ListPayload payload,
  skir.ItemId id,
  List<skir.PathSegment> segments,
  int offset,
  skir.DataValue? replacement,
  skir.DataValue Function({required Iterable<skir.ListItem_orMutable> items})
  rebuild,
) {
  final items = payload.items.toList();
  final index = items.indexWhere((item) => item.id == id);
  if (index < 0) {
    return PortablePathUnavailable("The collection item ${id.value} is absent");
  }
  final nested = _replaceValue(
    items[index].value,
    segments,
    offset + 1,
    replacement,
  );
  if (nested case PortablePathUnavailable(:final message)) {
    return PortablePathUnavailable(message);
  }
  items[index] = skir.ListItem(
    id: id,
    value: (nested as PortablePathValue<skir.DataValue>).value,
  );
  return PortablePathValue(rebuild(items: items));
}

/// Finds duplicate set values and map keys using structural DataValue equality.
/// This is separate from duplicate item ID admission and does not normalize
/// numeric representations or named wrappers before comparing values.
extension PortableCollectionDiagnostics on skir.DataValue {
  PortablePathResult<List<skir.ValuePath>> duplicateCollectionRows([
    skir.ValuePath? location,
  ]) {
    final path = location ?? skir.ValuePath(segments: const []);
    final duplicates = <skir.ValuePath>[];
    final pending = <_ValueVisit>[_ValueVisit(this, path, 0)];
    while (pending.isNotEmpty) {
      final visit = pending.removeLast();
      if (visit.depth > _maximumAuthoredValueDepth) {
        return const PortablePathUnavailable(
          "The authored value exceeded its depth limit",
        );
      }
      _collectDuplicateRows(visit, duplicates, pending);
    }
    return PortablePathValue(duplicates);
  }
}

void _collectDuplicateRows(
  _ValueVisit visit,
  List<skir.ValuePath> duplicates,
  List<_ValueVisit> pending,
) {
  final value = visit.value;
  final path = visit.path;
  final nextDepth = visit.depth + 1;
  switch (value) {
    case skir.DataValue_namedWrapper(:final value):
      pending.add(_ValueVisit(value.payload, path, nextDepth));
    case skir.DataValue_recordWrapper(:final value):
      for (final field in value.fields.toList().reversed) {
        pending.add(
          _ValueVisit(
            field.value,
            _append(path, skir.PathSegment.createField(name: field.name)),
            nextDepth,
          ),
        );
      }
    case skir.DataValue_listValueWrapper(:final value):
      for (final item in value.items.toList().reversed) {
        pending.add(
          _ValueVisit(
            item.value,
            _append(path, skir.PathSegment.createItem(id: item.id)),
            nextDepth,
          ),
        );
      }
    case skir.DataValue_setValueWrapper(:final value):
      final seen = <skir.DataValue>{};
      for (final item in value.items) {
        final itemPath = _append(
          path,
          skir.PathSegment.createItem(id: item.id),
        );
        if (!seen.add(item.value)) duplicates.add(itemPath);
        pending.add(_ValueVisit(item.value, itemPath, nextDepth));
      }
    case skir.DataValue_mapValueWrapper(:final value):
      final seen = <skir.DataValue>{};
      for (final row in value.rows) {
        final rowPath = _append(path, skir.PathSegment.createItem(id: row.id));
        if (!seen.add(row.key)) {
          duplicates.add(_append(rowPath, skir.PathSegment.mapKey));
        }
        pending
          ..add(
            _ValueVisit(
              row.value,
              _append(rowPath, skir.PathSegment.mapValue),
              nextDepth,
            ),
          )
          ..add(
            _ValueVisit(
              row.key,
              _append(rowPath, skir.PathSegment.mapKey),
              nextDepth,
            ),
          );
      }
    default:
      break;
  }
}

final class _ValueVisit {
  const _ValueVisit(this.value, this.path, this.depth);

  final skir.DataValue value;
  final skir.ValuePath path;
  final int depth;
}

skir.ValuePath _append(skir.ValuePath path, skir.PathSegment segment) =>
    skir.ValuePath(segments: [...path.segments, segment]);
