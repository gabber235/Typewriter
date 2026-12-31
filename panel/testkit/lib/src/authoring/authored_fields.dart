import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Where the field reached through [fields] sits in [resource].
skir.ValueLocation authoredFieldLocation(
  skir.ResourceId resource,
  Iterable<String> fields,
) => skir.ValueLocation(
  resource: resource,
  path: skir.ValuePath(
    segments: [
      for (final field in fields) skir.PathSegment.createField(name: field),
    ],
  ),
);

extension AuthoringFieldEdits on AuthoringEdit {
  /// Sets the payload of the field reached through [fields] in [resource];
  /// throws when it cannot be written.
  void setFieldPayload({
    required skir.ResourceId resource,
    required Iterable<String> fields,
    required skir.DataValue payload,
  }) {
    final result = setPayload(authoredFieldLocation(resource, fields), payload);
    if (result is PortablePathUnavailable<skir.AuthoringRecord>) {
      throw StateError(result.message);
    }
  }
}

extension AuthoringStateEdit on skir.AuthoringState {
  /// A new edit of this saved state, read with [catalog].
  AuthoringEdit edit({CheckedEditorCatalog? catalog}) => AuthoringEdit(
    generation: generation,
    resources: resources,
    links: links,
    catalog: catalog,
  );
}

extension EndpointBindingsAtPath on CheckedEditorCatalog {
  /// The relation endpoints [selection] declares for the value at [path].
  List<AppliedEndpointBinding> endpointBindingsAt(
    skir.TypeSelection selection,
    skir.ValuePath path,
  ) => endpointBindings(selection)
      .where(
        (binding) => _patternMatchesPath(binding.template.relativePath, path),
      )
      .toList(growable: false);
}

bool _patternMatchesPath(
  skir.RelativeFieldPattern pattern,
  skir.ValuePath path,
) {
  final expected = pattern.segments.toList(growable: false);
  final actual = path.segments.toList(growable: false);
  if (expected.length != actual.length) return false;
  for (var index = 0; index < expected.length; index++) {
    final matches = switch ((expected[index], actual[index])) {
      (
        skir.FieldPatternSegment_fieldWrapper(value: final field),
        skir.PathSegment_fieldWrapper(value: final segment),
      ) =>
        field.name == segment.name,
      (final pattern, skir.PathSegment_itemWrapper())
          when pattern == skir.FieldPatternSegment.items =>
        true,
      (final pattern, final segment)
          when pattern == skir.FieldPatternSegment.keys =>
        segment == skir.PathSegment.mapKey,
      (final pattern, final segment)
          when pattern == skir.FieldPatternSegment.values =>
        segment == skir.PathSegment.mapValue,
      _ => false,
    };
    if (!matches) return false;
  }
  return true;
}
