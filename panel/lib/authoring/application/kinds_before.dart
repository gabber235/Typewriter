import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "kinds_before.freezed.dart";

/// What a value was while it was of another kind.
@freezed
abstract class KindBefore with _$KindBefore {
  const factory KindBefore({
    /// What was stored there, or null when nothing was and its default counted.
    required skir.DataValue? stored,
  }) = _KindBefore;

  const KindBefore._();

  /// Puts it back at [at].
  void putBack(AuthoringEdit edit, skir.ValueLocation at) {
    if (stored case final value?) {
      edit.restore(at, value);
    } else {
      edit.unset(at);
    }
  }
}

/// Brings back what a value held as another kind, for as long as the change of
/// kind waits to be saved or discarded.
extension KindsBefore on RealmEditingBinding {
  /// Remembers what the value at [at] is now that it becomes a [next], and tells
  /// what it was the last time it was one. Null when it was not, or when it
  /// already is one with other type arguments.
  ///
  /// The waiting edits know it best, since what others saved meanwhile is in
  /// them too. They are gone once a value is back at what is saved, so what it
  /// is now is noted for then. Another save of the value ends the note: it may
  /// be older than what that saved.
  KindBefore? leaveKind(
    skir.ValueLocation at, {
    required skir.NamedTypeUse next,
  }) {
    final editing = workspace.workspace;
    final now = _KindAt.read(document, at);
    if (now == null || now.kind.type.definition == next.definition) return null;
    final wanted = now.kind.copyWith(type: next);
    final saved = editing.confirmed.storedAt(at);
    editing.keepNote(
      editingGroup,
      (at, now.kind),
      now.before,
      holds: (document) => document.storedAt(at) == saved,
    );
    for (final state in editing.passed(editingGroup)) {
      if (state.generation != document.generation) continue;
      final then = _KindAt.read(state, at);
      if (then?.kind == wanted) return then!.before;
    }
    return editing.noteOf(editingGroup, (at, wanted)) as KindBefore?;
  }
}

extension on AuthoringDocument {
  /// What is stored at [at], or null when nothing is.
  skir.DataValue? storedAt(skir.ValueLocation at) =>
      switch (resource(at.resource)?.readAt(at.path)) {
        PortablePathValue(:final value) => value,
        PortablePathUnavailable() || null => null,
      };
}

/// The kind of one value, and those of the values it is in. Inside another kind
/// the same place is another value.
@freezed
abstract class _Kind with _$Kind {
  const factory _Kind({
    required skir.NamedTypeUse type,
    required List<skir.TypeDefinitionId?> around,
  }) = __Kind;
}

/// What a value is at one moment, and as which kind.
@freezed
abstract class _KindAt with _$KindAt {
  const factory _KindAt({required _Kind kind, required KindBefore before}) =
      __KindAt;

  static _KindAt? read(AuthoringDocument document, skir.ValueLocation at) {
    final record = document.resource(at.resource);
    if (record == null) return null;
    skir.DataValue? inEffect(Iterable<skir.PathSegment> segments) =>
        switch (record.effectiveAt(
          skir.ValuePath(segments: segments),
          document.catalog,
        )) {
          PortablePathValue(:final value) => value,
          PortablePathUnavailable() => null,
        };
    final segments = at.path.segments;
    final kind = inEffect(segments)?.authoredActualType;
    if (kind == null) return null;
    return _KindAt(
      kind: _Kind(
        type: kind,
        around: [
          for (var length = 1; length < segments.length; length++)
            inEffect(segments.take(length))?.authoredActualType?.definition,
        ],
      ),
      before: KindBefore(stored: document.storedAt(at)),
    );
  }
}
