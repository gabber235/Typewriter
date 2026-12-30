import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Exposes typed path editing through one group in an [EditingWorkspace].
///
/// The view borrows its workspace, so disposal leaves the shared owner alive.
/// A creator that hands ownership of the workspace to the view releases it
/// through [onDispose]. `ValueEditingRegistration` supplies the borrowed form
/// for resource views retained by the local work session.
final class ValueEditing
    implements EditOwner, EditingControlOwner, EditingStageOwner {
  ValueEditing.fromWorkspace(
    this.workspace,
    this.groupId, {
    VoidCallback? onDispose,
  }) : _dispose = onDispose;
  final EditingWorkspace<ValueEditDocument, ValueEdit> workspace;
  final EditGroupId groupId;
  final VoidCallback? _dispose;
  @override
  EditGroupControl<ValueEditDocument, ValueEdit> bindControl() =>
      workspace.group(groupId);
  EditorDocument get document {
    final current = workspace.confirmed.metadata.document;
    final failure = workspace.state.failure;
    return failure is EditPreparationFailure
        ? current.copyWith(
            diagnostics: [...current.diagnostics, ...failure.diagnostics],
          )
        : current;
  }

  EditorSnapshot get snapshot => workspace.document.metadata;
  EditorCommitPolicy get commitPolicy => workspace.policyFor(groupId);
  bool get hasWork => workspace.state.groups.containsKey(groupId);
  List<EditorDiagnostic> get draftDiagnostics =>
      snapshot.validateDraft(workspace.document.value);
  @override
  skir.TypeUse get rootType => snapshot.document.rootType;
  @override
  CheckedEditorCatalog get catalog => snapshot.document.catalog;
  @override
  bool get readOnly =>
      snapshot.document.readOnly ||
      !workspace.canEdit(groupId) ||
      !workspace.document.exists;
  @override
  EditorValue value(skir.ValuePath path) => workspace.document.exists
      ? workspace.document.value.readEditorValue(path)
      : EditorValue.invalid([_valueDiagnostic("Deleted elsewhere", path)]);
  @override
  EditorMutationResult validate(skir.ValuePath path, skir.DataValue value) =>
      readOnly
      ? EditorMutationResult.invalid([
          _valueDiagnostic("The editor is read only", path),
        ])
      : snapshot.validate(path, value);
  @override
  EditorMutationResult update(skir.ValuePath path, skir.DataValue value) {
    final hold = workspace.holdStage();
    try {
      final admitted = validate(path, value);
      if (admitted is! AppliedEditorMutation) return admitted;
      final phase = workspace.state.groups[groupId]?.phase;
      if (phase != null && phase.blocked && !phase.submitted) {
        workspace.replacePending(
          groupId,
          (observation, edit) =>
              edit.paths.every((edited) => edited.isAtOrBelow(path))
              ? edit.copyWith(baseline: observation)
              : edit,
        );
      }
      final before = workspace.document;
      final next = before.value.replacingEditorValue(path, admitted.value);
      if (next == null) {
        return EditorMutationResult.invalid([
          _valueDiagnostic("The editor path is unavailable", path),
        ]);
      }
      final result = workspace.stage(
        groupId,
        ValueEdit(
          baseline: before,
          proposed: next,
          paths: {path},
          mutations: [EditorSetValue(path, admitted.value)],
        ),
      );
      return result is EditStageRejected
          ? EditorMutationResult.invalid([
              _valueDiagnostic(result.message, path),
            ])
          : admitted;
    } finally {
      hold.release();
    }
  }

  @override
  EditingStageHold holdStage() => workspace.holdStage();
  @override
  EditorInteractionSession beginInteraction(skir.ValuePath path) =>
      ValueEditingInteraction(path, workspace.beginInteraction(groupId, path));
  @override
  void addListener(VoidCallback listener) => workspace.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      workspace.removeListener(listener);
  @override
  void dispose() => _dispose?.call();
}

/// An interaction view of the common reversible gate.
final class ValueEditingInteraction implements EditorInteractionSession {
  const ValueEditingInteraction(this.path, this.interaction);
  @override
  final skir.ValuePath path;
  final EditInteraction<ValueEditDocument, ValueEdit> interaction;
  @override
  bool get active => interaction.active;
  @override
  Future<void> commit() => interaction.commit();
  @override
  void cancel() => interaction.cancel();
}

EditorDiagnostic _valueDiagnostic(String message, [skir.ValuePath? path]) =>
    EditorDiagnostic(
      code: EditorDiagnosticCode.mutationConflict,
      message: message,
      path: path ?? editorRootPath,
    );
