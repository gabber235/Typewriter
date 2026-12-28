import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One place in a record that is not what it was.
@immutable
final class FieldDifference {
  const FieldDifference({
    required this.names,
    required this.path,
    this.before,
    this.after,
  });

  /// What a person calls the place, from the outside in.
  final List<String> names;
  final skir.ValuePath path;

  /// The field of the record it is in, which many places can share.
  String get field => switch (path.segments.first) {
    skir.PathSegment_fieldWrapper(:final value) => value.name.titleCase(),
    _ => names.first,
  };

  /// Null for something that was added.
  final skir.DataValue? before;

  /// Null for something that was removed.
  final skir.DataValue? after;
}

/// Every place where [now] is not what [before] was, each as deep down as both
/// still have the same shape. Items keep their identity, so one that is added
/// in the middle of a list changes nothing about the others.
List<FieldDifference> differencesBetween(
  skir.AuthoringRecord before,
  skir.AuthoringRecord now,
) {
  final found = <FieldDifference>[];
  _compareFields(before.fields, now.fields, const [], const [], found);
  return found;
}

/// Every field [record] has, as something that was not there before. Fields
/// nobody filled in tell nothing about it.
List<FieldDifference> fieldsAdded(skir.AuthoringRecord record) => [
  for (final it in _filled(record.fields))
    FieldDifference(names: it.names, path: it.path, after: it.value),
];

/// Every field [record] had before it was removed.
List<FieldDifference> fieldsRemoved(skir.AuthoringRecord record) => [
  for (final it in _filled(record.fields))
    FieldDifference(names: it.names, path: it.path, before: it.value),
];

/// One place in a record a person fills in, and what is there.
@immutable
final class FieldPlace {
  const FieldPlace(this.names, this.path, this.value);

  /// What a person calls the place, from the outside in.
  final List<String> names;
  final skir.ValuePath path;
  final skir.DataValue value;
}

/// Every place in [fields], as deep down as it goes. One without anything in it
/// is a place too.
List<FieldPlace> placesIn(Iterable<skir.FieldValue> fields) =>
    _filled(fields, orEmpty: true).toList();

/// What is filled in somewhere in [fields], each as deep down as it goes, with
/// the places that hold nothing as well [orEmpty].
Iterable<FieldPlace> _filled(
  Iterable<skir.FieldValue> fields, {
  List<String> names = const [],
  List<skir.PathSegment> path = const [],
  bool orEmpty = false,
}) sync* {
  for (final field in fields) {
    yield* _filledValue(
      field.value,
      [...names, field.name.titleCase()],
      [...path, skir.PathSegment.createField(name: field.name)],
      orEmpty: orEmpty,
    );
  }
}

Iterable<FieldPlace> _filledValue(
  skir.DataValue value,
  List<String> names,
  List<skir.PathSegment> path, {
  required bool orEmpty,
}) sync* {
  if (value.isEmptyValue) {
    if (orEmpty) yield FieldPlace(names, skir.ValuePath(segments: path), value);
    return;
  }
  final payload = value.authoredPayload;
  if (payload case skir.DataValue_recordWrapper(:final value)) {
    yield* _filled(value.fields, names: names, path: path, orEmpty: orEmpty);
    return;
  }
  final items = value.authoredItems;
  if (items == null) {
    yield FieldPlace(names, skir.ValuePath(segments: path), value);
    return;
  }
  for (final (index, item) in items.indexed) {
    yield* _filledValue(
      item.value,
      [...names.take(names.length - 1), "${names.last} ${index + 1}"],
      [...path, skir.PathSegment.createItem(id: item.id)],
      orEmpty: orEmpty,
    );
  }
}

extension on skir.DataValue {
  bool get isEmptyValue =>
      this == skir.DataValue.unfilled ||
      this == skir.DataValue.null_ ||
      switch (this) {
        skir.DataValue_stringValueWrapper(:final value) => value.isEmpty,
        skir.DataValue_namedWrapper(:final value) => value.payload.isEmptyValue,
        _ => authoredItems?.isEmpty ?? false,
      };
}

void _compareFields(
  Iterable<skir.FieldValue> before,
  Iterable<skir.FieldValue> now,
  List<String> names,
  List<skir.PathSegment> path,
  List<FieldDifference> found,
) {
  final old = {for (final field in before) field.name: field.value};
  final current = {for (final field in now) field.name: field.value};
  for (final name in {...current.keys, ...old.keys}) {
    _compare(
      old[name],
      current[name],
      [...names, name.titleCase()],
      [...path, skir.PathSegment.createField(name: name)],
      found,
    );
  }
}

void _compare(
  skir.DataValue? before,
  skir.DataValue? now,
  List<String> names,
  List<skir.PathSegment> path,
  List<FieldDifference> found,
) {
  if (before == now) return;
  final known = found.length;
  switch ((before, now)) {
    case (
          skir.DataValue_namedWrapper(value: final old),
          skir.DataValue_namedWrapper(value: final current),
        )
        when old.actualType == current.actualType:
      return _compare(old.payload, current.payload, names, path, found);
    case (
      skir.DataValue_recordWrapper(value: final old),
      skir.DataValue_recordWrapper(value: final current),
    ):
      _compareFields(old.fields, current.fields, names, path, found);
    case (
      skir.DataValue_listValueWrapper(value: final old),
      skir.DataValue_listValueWrapper(value: final current),
    ):
      _compareItems(
        {for (final item in old.items) item.id: item.value},
        {for (final item in current.items) item.id: item.value},
        names,
        path,
        found,
      );
    case (
      skir.DataValue_mapValueWrapper(value: final old),
      skir.DataValue_mapValueWrapper(value: final current),
    ):
      _compareItems(
        {for (final row in old.rows) row.id: row.value},
        {for (final row in current.rows) row.id: row.value},
        names,
        path,
        found,
      );
    default:
  }
  // Something else about it changed, such as the order of a list.
  if (found.length == known) {
    found.add(
      FieldDifference(
        names: names,
        path: skir.ValuePath(segments: path),
        before: before,
        after: now,
      ),
    );
  }
}

void _compareItems(
  Map<skir.ItemId, skir.DataValue> before,
  Map<skir.ItemId, skir.DataValue> now,
  List<String> names,
  List<skir.PathSegment> path,
  List<FieldDifference> found,
) {
  void compare(skir.ItemId id, int index) => _compare(
    before[id],
    now[id],
    [...names.take(names.length - 1), "${names.last} ${index + 1}"],
    [...path, skir.PathSegment.createItem(id: id)],
    found,
  );
  now.keys.forEachIndexed((index, id) => compare(id, index));
  before.keys.forEachIndexed((index, id) {
    if (!now.containsKey(id)) compare(id, index);
  });
}
