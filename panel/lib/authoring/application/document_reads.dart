part of "realm_edit_model.dart";

/// The document that [_now] gives, with each read of it noted in [_reads].
final class _ReadDocument extends AuthoringDocument {
  const _ReadDocument(this._reads, this._now) : super._();

  final RememberedReads<Object?> _reads;
  final AuthoringDocument Function() _now;

  @override
  CheckedEditorCatalog get catalog => _reads.note(#catalog, () => _now().catalog);

  @override
  Map<skir.ResourceId, skir.AuthoringResource> get entries =>
      _ReadMap(_reads, #entries, () => _now().entries);

  @override
  List<skir.LinkProjection> get links =>
      _reads.note(#links, () => _now().links);

  @override
  int get revision => _reads.note(#revision, () => _now().revision);

  @override
  skir.AuthoringObservationId? get confirmedObservation =>
      _reads.note(#confirmedObservation, () => _now().confirmedObservation);

  @override
  skir.AdmissionWindow? get window => _reads.note(#window, () => _now().window);

  @override
  List<LocatedInitializationFinding> get initializationFindings =>
      _reads.note(#initializationFindings, () => _now().initializationFindings);

  @override
  AuthoringRelationIndex get relations => AuthoringRelationIndex(
    parents: _ReadMap(_reads, #parents, () => _now().relations.parents),
    children: _ReadMap(_reads, #children, () => _now().relations.children),
    problems: _reads.note(#problems, () => _now().relations.problems),
    resourceProblems: _ReadMap(
      _reads,
      #resourceProblems,
      () => _now().relations.resourceProblems,
    ),
  );

  @override
  skir.AuthoringRecord? resource(skir.ResourceId id) =>
      _reads.note((#resource, id), () => _now().resource(id));

  @override
  PortablePathResult<skir.DataValue> read(skir.ValueLocation location) =>
      _reads.note((#read, location), () => _now().read(location));

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}

/// A map of a document that remembers which keys were asked for.
final class _ReadMap<K, V> extends UnmodifiableMapBase<K, V> {
  _ReadMap(this._reads, this._name, this._map);

  final RememberedReads<Object?> _reads;
  final Symbol _name;
  final Map<K, V> Function() _map;

  @override
  V? operator [](Object? key) =>
      _reads.note((_name, key), () => _map()[key]);

  @override
  bool containsKey(Object? key) =>
      _reads.note((_name, #has, key), () => _map().containsKey(key));

  @override
  Iterable<K> get keys =>
      _reads.note((_name, #keys), () => _map().keys.toList());
}

extension TrackedDocument on AuthoringDocument {
  /// This document without anybody who remembers what is read of it. What is
  /// kept, or compared after waiting, is this one.
  AuthoringDocument get untracked => switch (this) {
    _ReadDocument(:final _now) => _now().untracked,
    _ => this,
  };

  /// Works [read] out as one answer, known by [key]. What it goes through does
  /// not count, only whether the answer changes.
  T answer<T>(Object key, T Function(AuthoringDocument document) read) =>
      switch (this) {
        _ReadDocument(:final _reads, :final _now) => _reads.note((
          #answer,
          key,
        ), () => _now().answer(key, read)),
        _ => read(this),
      };
}
