import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What a creator reads about a field without the field in front of them.
extension FieldWords on CheckedEditorCatalog {
  /// What the inspector calls the fields on the way to [path] in [record], from
  /// the outside in, such as "Message, Color". Empty for the whole record.
  ///
  /// A record that holds one thing shows as that thing, so the field inside it
  /// is left out, as the inspector does.
  String fieldInWords(skir.AuthoringRecord record, skir.ValuePath path) {
    final value = skir.DataValue.createRecord(fields: record.fields);
    final segments = path.segments.toList();
    final words = <String>[];
    for (final (index, segment) in segments.indexed) {
      if (segment is! skir.PathSegment_fieldWrapper) continue;
      final owner = index == 0
          ? record.configuration
          : _ownerAt(
              record.configuration,
              skir.ValuePath(segments: segments.take(index)),
              value,
            );
      if (index > 0 && owner != null && fields(owner).length == 1) continue;
      final name = segment.value.name;
      words.add(
        (owner == null ? null : fieldText(owner, name, (it) => it.label)) ??
            name.sentenceCase(),
      );
    }
    return words.join(", ");
  }

  /// A text the inspector shows at [field] of [owner], which [read] picks. Null
  /// when nobody wrote one, or when it depends on the value.
  String? fieldText(
    skir.TypeSelection owner,
    String field,
    skir.ExpressionNode? Function(skir.BoundControl control) read,
  ) => switch (fieldPresentation(
    owner,
    field,
    skir.PresentationRole.inspector,
  )) {
    SelectedEditorFieldPresentation(:final node) => switch (node.boundControl) {
      final control? => switch (read(control)) {
        skir.ExpressionNode_literalWrapper(:final value) =>
          value.authoredString?.nullIfEmpty,
        _ => null,
      },
      null => null,
    },
    _ => null,
  };

  /// The type of the record at [path], by the kind that is chosen there.
  skir.TypeSelection? _ownerAt(
    skir.TypeSelection root,
    skir.ValuePath path,
    skir.DataValue value,
  ) {
    final position = positionAt(root, path, value);
    final use = switch (position?.value) {
      skir.DataValue_namedWrapper(:final value) => value.actualType,
      _ => namedUse(position?.declared),
    };
    return use == null ? null : selectionOfUse(use);
  }
}
