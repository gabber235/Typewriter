import "package:typewriter_panel/typewriter_panel.dart";

part "inspection.g.dart";

/// Adapts the global selectable selection to resources supported by the
/// inspector.
///
/// [selectedProvider] remains the source of truth for identifiers and focus is
/// not consulted. A selection containing an unsupported selectable produces an
/// empty inspection rather than a partial editor. One with nothing to inspect is
/// left out.
@riverpod
AsyncValue<List<InspectableSelectable>> inspectedSelection(Ref ref) {
  final selectedAsync = ref.watch(selectedProvider);
  if (selectedAsync.mapUnready<List<InspectableSelectable>>()
      case final value?) {
    return value;
  }
  final selection = selectedAsync.requireValue;
  if (selection.any((selectable) => selectable is! InspectableSelectable)) {
    return AsyncData([]);
  }
  return AsyncData([
    for (final selectable in selection.cast<InspectableSelectable>())
      if (selectable.hasInspection) selectable,
  ]);
}

/// Whether the inspector should occupy space for the current selection.
///
/// When no retained selection value is available, loading and errors keep the
/// pane visible. The session retains its installed graph until a new selection
/// can be built; temporary provider states do not replace it.
@riverpod
bool hasInspectableSelection(Ref ref) {
  return ref.watch(inspectedSelectionProvider).value?.isNotEmpty ?? true;
}

/// Owns the inspection graph and its temporary composite editor lifetime.
///
/// The provider is scoped to local work, because resource owners and drafts are
/// scoped to the same workspace session.
@riverpod
InspectionSession inspectionSession(Ref ref) {
  ref.watch(localWorkScopeProvider);
  final session = InspectionSession(ref);
  ref.onDispose(session.dispose);
  return session;
}
