import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Keeps [draft] at the value saved at [at] until the user changes it.
///
/// A value a server fills there, and taking that back, so show in the draft at
/// once. What the user typed is never replaced. The caller owns [draft] and
/// disposes this first.
final class FollowedDraft {
  FollowedDraft({required this.editing, required this.draft, required this.at})
    : _seen = draft.value {
    editing.addListener(_follow);
  }

  final RealmEditing editing;
  final OperationInputDraft draft;
  final skir.ValueLocation at;
  skir.DataValue _seen;

  skir.DataValue? get _saved =>
      switch (editing.document.resource(at.resource)?.readAt(at.path)) {
        PortablePathValue(:final value) => value,
        _ => null,
      };

  /// Whether the user sees what is saved, so a server may replace it.
  bool get showsSaved => draft.value == _saved;

  void _follow() {
    final saved = _saved;
    if (saved == null || saved == _seen) return;
    if (draft.value == _seen) draft.write(editorRootPath, saved);
    _seen = saved;
  }

  void dispose() => editing.removeListener(_follow);
}
