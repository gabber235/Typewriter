part of "realm_edit_model.dart";

/// Reads exact authoring witnesses without changing local intent.
@freezed
abstract class AuthoringFacts with _$AuthoringFacts {
  const factory AuthoringFacts({
    required Map<skir.ResourceId, skir.AuthoringRecord> resources,
    required List<skir.LinkProjection> links,
    CheckedEditorCatalog? catalog,
  }) = _AuthoringFacts;
  const AuthoringFacts._();

  factory AuthoringFacts.capture({
    required Map<skir.ResourceId, skir.AuthoringRecord> resources,
    required Iterable<skir.LinkProjection> links,
    CheckedEditorCatalog? catalog,
  }) => AuthoringFacts(
    catalog: catalog,
    resources: Map.unmodifiable(resources),
    links: List.unmodifiable(links),
  );

  List<skir.ExpectationConflict> conflicts(
    Iterable<skir.EditExpectation> expectations,
  ) {
    final result = <skir.ExpectationConflict>[];
    for (final expected in expectations) {
      final actual = observe(expected);
      if (!_sameExpectation(expected, actual)) {
        result.add(
          skir.ExpectationConflict(expected: expected, actual: actual),
        );
      }
    }
    return List.unmodifiable(result);
  }

  /// Whether everything a check read still holds here. What a name means
  /// comes from extension hooks, which only the realm runs, so the panel keeps
  /// the realm's answer for a scope until the realm checks again.
  bool holds(Iterable<skir.CheckEvidence> evidence) => conflicts([
    for (final entry in evidence)
      if (entry case skir.CheckEvidence_factWrapper(:final value)) value,
  ]).isEmpty;

  skir.EditExpectation observe(skir.EditExpectation expected) {
    skir.DataValue? value(skir.ValueLocation at) {
      final record = resources[at.resource];
      if (record == null) return null;
      if (at.path.segments.isEmpty) {
        return skir.DataValue.createRecord(fields: record.fields);
      }
      return switch (record.readAt(at.path)) {
        PortablePathValue(:final value) => value,
        _ => null,
      };
    }

    // A sibling write may materialize an inherited record without changing its type.
    skir.TypeSelection? configuration(skir.ValueLocation at) {
      final record = resources[at.resource];
      if (record == null || at.path.segments.isEmpty) {
        return record?.configuration;
      }
      return switch (record.effectiveAt(at.path, catalog)) {
        PortablePathValue(value: skir.DataValue_namedWrapper(:final value)) =>
          selectionOfUse(value.actualType),
        _ => null,
      };
    }

    return switch (expected) {
      skir.EditExpectation_valueWrapper(value: final expected) =>
        skir.EditExpectation.createValue(
          at: expected.at,
          expected: value(expected.at),
        ),
      skir.EditExpectation_resourceWrapper(:final value) =>
        skir.EditExpectation.createResource(
          id: value.id,
          expected: resources[value.id],
        ),
      skir.EditExpectation_existsWrapper(value: final exists) =>
        skir.EditExpectation.createExists(
          at: exists.at,
          expected: exists.at.path.segments.isEmpty
              ? resources.containsKey(exists.at.resource)
              : value(exists.at) != null,
        ),
      skir.EditExpectation_configurationWrapper(value: final config) =>
        skir.EditExpectation.createConfiguration(
          at: config.at,
          expected: configuration(config.at),
        ),
      skir.EditExpectation_resourceIdsWrapper() =>
        skir.EditExpectation.wrapResourceIds(
          resources.keys.toList()..sort((a, b) => a.value.compareTo(b.value)),
        ),
      skir.EditExpectation_linksWrapper(:final value) =>
        skir.EditExpectation.createLinks(
          resource: value.resource,
          contract: value.contract,
          direction: value.direction,
          expected: links
              .where(
                (link) =>
                    link.contract == value.contract &&
                    switch (value.direction) {
                      skir.TraversalDirection.forward =>
                        link.first == value.resource,
                      skir.TraversalDirection.reverse =>
                        link.second == value.resource,
                      skir.TraversalDirection.both =>
                        link.first == value.resource ||
                            link.second == value.resource,
                      _ => false,
                    },
              )
              .toSet()
              .toList(),
        ),
      skir.EditExpectation_typesWrapper(:final value) =>
        skir.EditExpectation.createTypes(
          resource: value.resource,
          expected: resources[value.resource]?.types ?? const [],
        ),
      _ => throw StateError("Unknown edit expectation"),
    };
  }
}

/// The facts of each document, which copy all it holds. An edit compares the same
/// few documents many times.
final _captured = Expando<AuthoringFacts>();

extension AuthoringDocumentFacts on AuthoringDocument {
  AuthoringFacts get facts => answer(#facts, (document) => document._facts);

  AuthoringFacts get _facts => _captured[this] ??= AuthoringFacts.capture(
    catalog: catalog,
    resources: resources,
    links: links,
  );
}
