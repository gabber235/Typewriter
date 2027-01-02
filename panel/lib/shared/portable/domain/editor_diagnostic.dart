import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "editor_diagnostic.freezed.dart";

enum EditorDiagnosticCode { invalidPath, invalidValue, mutationConflict }

@freezed
abstract class EditorDiagnostic with _$EditorDiagnostic {
  const factory EditorDiagnostic({
    required EditorDiagnosticCode code,
    required String message,
    skir.ValuePath? path,
    @Default(skir.DiagnosticSeverity.error) skir.DiagnosticSeverity severity,
    @Default({}) Map<String, String> details,
  }) = _EditorDiagnostic;
}

extension EditorValuePathOperations on skir.ValuePath {
  /// The fields a person passes on the way there, such as "Message, Color".
  /// Empty for the whole value. What a field holds as its `value` is called
  /// after that field.
  String get inWords {
    final names = [
      for (final segment in segments)
        if (segment case skir.PathSegment_fieldWrapper(:final value))
          value.name,
    ];
    if (names.length > 1 && names.last == "value") names.removeLast();
    return names.map((name) => name.sentenceCase()).join(", ");
  }

  /// Renders a stable path for diagnostic reports without protocol serialization.
  String get diagnosticLabel =>
      r"$" +
      segments
          .map(
            (segment) => switch (segment) {
              skir.PathSegment_fieldWrapper(:final value) => ".${value.name}",
              skir.PathSegment_itemWrapper(:final value) =>
                "[${value.id.value}]",
              final value when value == skir.PathSegment.mapKey => "[key]",
              final value when value == skir.PathSegment.mapValue => "[value]",
              _ => "[?]",
            },
          )
          .join();

  skir.ValuePath field(String name) => skir.ValuePath(
    segments: [
      ...segments,
      skir.PathSegment.createField(name: name),
    ],
  );

  /// The item [id] of the collection here, or the [branch] of that map row.
  skir.ValuePath item(skir.ItemId id, [skir.PathSegment? branch]) =>
      skir.ValuePath(
        segments: [
          ...segments,
          skir.PathSegment.createItem(id: id),
          ?branch,
        ],
      );

  /// The fields on this path the way a form names them.
  String get said => [
    for (final segment in segments)
      if (segment case skir.PathSegment_fieldWrapper(:final value))
        value.name.titleCase(),
  ].join(", ");

  /// Whether this is an item of the list at [list], and not deeper in one.
  bool isItemOf(skir.ValuePath list) =>
      segments.length == list.segments.length + 1 &&
      skir.ValuePath(segments: segments.take(list.segments.length)) == list;

  skir.ValuePath followedBy(skir.ValuePath suffix) =>
      skir.ValuePath(segments: [...segments, ...suffix.segments]);

  /// The path of the innermost collection item this path is at or in, or null
  /// when it is in none.
  skir.ValuePath? get innermostItem {
    final path = segments.toList();
    final last = path.lastIndexWhere(
      (segment) => segment is skir.PathSegment_itemWrapper,
    );
    return last < 0 ? null : skir.ValuePath(segments: path.take(last + 1));
  }

  bool isAtOrBelow(skir.ValuePath ancestor) {
    if (segments.length < ancestor.segments.length) return false;
    for (var index = 0; index < ancestor.segments.length; index++) {
      if (segments.elementAt(index) != ancestor.segments.elementAt(index)) {
        return false;
      }
    }
    return true;
  }
}

extension EditorCanonicalValueOperations on skir.DataValue {
  skir.DataValue? editorValueAt(skir.ValuePath path) => switch (readAt(path)) {
    PortablePathValue(:final value) => value,
    PortablePathUnavailable() => null,
  };

  skir.DataValue? replacingEditorValue(
    skir.ValuePath path,
    skir.DataValue replacement,
  ) => switch (replaceAt(path, replacement)) {
    PortablePathValue(:final value) => value,
    PortablePathUnavailable() => null,
  };
}

skir.ValuePath get editorRootPath => skir.ValuePath(segments: const []);
