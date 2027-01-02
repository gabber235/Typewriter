part of "realm_edit_model.dart";

/// A complete immutable observation, paired with the catalog that interprets it.
///
/// Display queries use this value without collecting save expectations.
/// Unfinished authored values survive every working publication.
/// Relation indexes by document identity. A document is immutable, so its
/// index never goes stale.
final _relationIndexes = Expando<AuthoringRelationIndex>();

@freezed
abstract class AuthoringDocument
    with _$AuthoringDocument
    implements RememberedAuthoringView {
  const factory AuthoringDocument({
    required CheckedEditorCatalog catalog,
    required Map<skir.ResourceId, skir.AuthoringResource> entries,
    required List<skir.LinkProjection> links,
    @Default(0) int revision,
    skir.AuthoringObservationId? confirmedObservation,

    /// The Realm's window a save of this saved state carries; null for a
    /// document no Realm reported.
    skir.AdmissionWindow? window,
    @Default([]) List<LocatedInitializationFinding> initializationFindings,
  }) = _AuthoringDocument;

  const AuthoringDocument._();

  factory AuthoringDocument.fromState(
    skir.AuthoringState state, {
    required CheckedEditorCatalog catalog,
  }) {
    if (state.generation != catalog.snapshot.generation) {
      throw StateError("The authoring state and catalog do not match");
    }
    return AuthoringDocument(
      catalog: catalog,
      confirmedObservation: state.confirmedObservation,
      window: state.window,
      entries: Map.unmodifiable({
        for (final entry in state.resources) entry.id: entry,
      }),
      links: List.unmodifiable(state.links),
    );
  }

  /// The ownership index of this document, derived once per document.
  AuthoringRelationIndex get relations =>
      _relationIndexes[this] ??= AuthoringRelationIndex.fromDocument(this);

  /// This document, read with what the Realm said its [types] mean.
  AuthoringDocument withContentTypes(ContentTypes types) {
    final known = copyWith(catalog: catalog.withContent(types));
    // Who owns what does not depend on them.
    _relationIndexes[known] = relations;
    return known;
  }

  @override
  skir.CatalogGeneration get generation => catalog.snapshot.generation;
  skir.AuthoringResource? entry(skir.ResourceId id) => entries[id];
  @override
  skir.AuthoringRecord? resource(skir.ResourceId id) => entries[id]?.content;

  /// The type of [id] with its arguments, or null when it is not there.
  skir.TypeSelection? configurationOf(skir.ResourceId id) =>
      answer((#configuration, id), (it) => it.resource(id)?.configuration);

  /// How [id] names and marks itself, or null when it is not there.
  skir.ResourceAppearance? appearanceOf(skir.ResourceId id) => answer(
    (#appearance, id),
    (it) => switch (it.resource(id)) {
      final record? => it.catalog.appearanceOf(record),
      null => null,
    },
  );

  @override
  Map<skir.ResourceId, skir.AuthoringRecord> get resources =>
      _DocumentContents(entries);
  @override
  AuthoringDocument rememberedBy(
    RememberedReads<Object?> reads,
    PortableAuthoringView Function() now,
  ) => _ReadDocument(reads, () => now() as AuthoringDocument);
  @override
  skir.DataValue defaultValue(skir.TypeUse? type) =>
      _AuthoringDefaults(catalog).forType(type);
  @override
  PortablePathResult<skir.DataValue> read(skir.ValueLocation location) =>
      resource(location.resource)
          ?.heldBy(location.resource, catalog)
          .effectiveAt(location.path, catalog) ??
      const PortablePathUnavailable("The resource is absent");
}

/// What the resources of [_entries] hold, without a copy of all of them.
final class _DocumentContents
    extends UnmodifiableMapBase<skir.ResourceId, skir.AuthoringRecord> {
  _DocumentContents(this._entries);

  final Map<skir.ResourceId, skir.AuthoringResource> _entries;

  @override
  skir.AuthoringRecord? operator [](Object? key) => _entries[key]?.content;

  @override
  bool containsKey(Object? key) => _entries.containsKey(key);

  @override
  Iterable<skir.ResourceId> get keys => _entries.keys;
}

@freezed
abstract class AuthoringScope with _$AuthoringScope {
  const factory AuthoringScope({
    required skir.RecordId organizationId,
    required skir.RecordId realmId,
  }) = _AuthoringScope;
}

/// A preparation finding witnessed by the value returned for its target.
/// Later edits invalidate this evidence instead of moving the finding forward.
@freezed
abstract class LocatedInitializationFinding
    with _$LocatedInitializationFinding {
  const factory LocatedInitializationFinding({
    required skir.ValueLocation location,
    required skir.InitializationDiagnostic diagnostic,
    required skir.DiagnosticEvidence evidence,
  }) = _LocatedInitializationFinding;
}
