import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Where resources come to stand that go to a page while nobody shows a place on
/// it, such as when they are dropped on its name.
extension ResourceSettling on AuthoringDocument {
  /// The middle of the place [arriving] get together on the canvas of [page], in
  /// grid units. Null when the page is no canvas. [near] is what a person looked
  /// at there last.
  Offset? settlingOn(
    skir.ResourceId page,
    Iterable<skir.ResourceId> arriving, {
    Offset? near,
  }) {
    final shown = shownOn(page);
    final layout = switch (shown?.layout) {
      skir.ResourcesLayout_graphWrapper(:final value) => value,
      _ => null,
    };
    if (shown == null || layout == null) return null;
    final (:down, :back) = switch (layout.direction.kind) {
      skir.GraphDirection_kind.rightToLeftConst => (down: false, back: true),
      skir.GraphDirection_kind.topToBottomConst => (down: true, back: false),
      skir.GraphDirection_kind.bottomToTopConst => (down: true, back: true),
      _ => (down: false, back: false),
    };
    GraphIdentifier idOf(skir.ResourceId id) => GraphIdentifier(id.value);
    final cards = {
      for (final id in arriving)
        if (resource(id) case final record?
            when catalog.placementField(record.configuration) != null)
          idOf(id):
              record.graphRect(catalog) ??
              GraphGridRect(x: 0, y: 0, width: 1, height: 1),
    };
    final others = {
      for (final id in linkedAt(
        skir.ValueLocation(resource: page, path: shown.control.binding.path),
      ))
        if (!cards.containsKey(idOf(id)))
          idOf(id): ?resource(id)?.graphRect(catalog),
    };
    final known = {...cards.keys, ...others.keys};
    return GraphSettling(
      others: others,
      near: near,
      links: [
        for (final link in links)
          if ((idOf(link.first), idOf(link.second)) case (final from, final to)
              when known.contains(from) && known.contains(to))
            // Against the reading direction a line leads to where it starts.
            if (back) (to, from) else (from, to),
      ],
    ).place(cards, flowsDown: down).values.graphBounds?.center;
  }

  /// The [input] of [operation] with a place for its [targets] on the page they
  /// go to, or null when it asks for none or a person showed one.
  ({skir.DataValue input, skir.ResourceId page})? withSettling(
    skir.ResourceOperationDefinition operation,
    skir.DataValue input,
    Iterable<skir.ResourceId> targets, {
    required Offset? Function(skir.ResourceId page) near,
  }) {
    final drop = operation.drop;
    final actual = input.authoredActualType;
    if (drop == null || actual == null) return null;
    final (:field, :type) = switch (_anchorField(actual)) {
      final found? => found,
      null => (field: null, type: null),
    };
    if (field == null || type == null) return null;
    final at = editorRootPath.field(field);
    if (input.editorValueAt(at) is skir.DataValue_namedWrapper) return null;
    final page = switch (input.editorValueAt(drop.input)?.authoredString) {
      final value? when value.isNotEmpty => skir.ResourceId(value: value),
      _ => null,
    };
    if (page == null) return null;
    final middle = settlingOn(page, targets, near: near(page));
    if (middle == null) return null;
    return switch (input.replaceAt(at, placementAnchor(type, middle))) {
      PortablePathValue(:final value) => (input: value, page: page),
      PortablePathUnavailable() => null,
    };
  }

  ({String field, skir.NamedTypeUse type})? _anchorField(
    skir.NamedTypeUse actual,
  ) {
    for (final field in catalog.fields(selectionOfUse(actual))) {
      if (placementAnchorOf(field.type) case final type?) {
        return (field: field.template.key, type: type);
      }
    }
    return null;
  }
}

/// The anchor type that [type] is, leaving out that it may be empty.
skir.NamedTypeUse? placementAnchorOf(skir.TypeUse? type) => switch (type) {
  skir.TypeUse_nullableWrapper(:final value) => placementAnchorOf(value.value),
  skir.TypeUse_namedWrapper(:final value)
      when value.definition == placementAnchorTypeRef =>
    value,
  _ => null,
};

/// A value of the anchor [type] that stands at [at], in grid units.
skir.DataValue placementAnchor(skir.NamedTypeUse type, Offset at) =>
    skir.DataValue.createNamed(
      actualType: type,
      payload: skir.DataValue.createRecord(
        fields: [
          skir.FieldValue(name: "x", value: skir.DataValue.wrapFloat(at.dx)),
          skir.FieldValue(name: "y", value: skir.DataValue.wrapFloat(at.dy)),
        ],
      ),
    );
