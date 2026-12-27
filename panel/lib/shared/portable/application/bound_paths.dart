import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The framework's `BoundPath<T>`: the address of one saved field that takes a
/// T. It says where and permits nothing.
final _boundPath = skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(
    namespace: "typewriter",
    name: "BoundPath",
  ),
  revision: 1,
);

extension BoundPathLocation on skir.ValueLocation {
  /// This place as a BoundPath that takes a value of [type].
  skir.DataValue toBoundPath(skir.TypeUse type) => skir.DataValue.createNamed(
    actualType: skir.NamedTypeUse(definition: _boundPath, arguments: [type]),
    payload: skir.DataValue.wrapValueLocation(this),
  );
}

extension EventDestination on skir.DataValue {
  /// The saved field this event asks a server to fill, or null for an event
  /// that fills none. The gateway refuses one that names several.
  skir.ValueLocation? get destination => _boundPlaces.firstOrNull?.at;

  /// The type of the value a server fills [destination] with.
  skir.TypeUse? get filledType => _boundPlaces.firstOrNull?.takes;

  /// Every field this value names, at any depth and in the order they are
  /// written. The gateway and the Realm look in the same places, so an event
  /// they take for an edit is one here too.
  Iterable<({skir.ValueLocation at, skir.TypeUse takes})> get _boundPlaces =>
      switch (this) {
        skir.DataValue_namedWrapper(:final value)
            when value.actualType.definition == _boundPath =>
          switch (value.payload) {
            skir.DataValue_valueLocationWrapper(value: final location)
                when location.path.segments.isNotEmpty &&
                    value.actualType.arguments.length == 1 =>
              [(at: location, takes: value.actualType.arguments.single)],
            _ => const [],
          },
        skir.DataValue_namedWrapper(:final value) => value.payload._boundPlaces,
        skir.DataValue_recordWrapper(:final value) => value.fields.expand(
          (field) => field.value._boundPlaces,
        ),
        skir.DataValue_listValueWrapper(:final value) ||
        skir.DataValue_setValueWrapper(
          :final value,
        ) => value.items.expand((item) => item.value._boundPlaces),
        skir.DataValue_mapValueWrapper(:final value) => value.rows.expand(
          (row) => row.key._boundPlaces.followedBy(row.value._boundPlaces),
        ),
        _ => const [],
      };
}
