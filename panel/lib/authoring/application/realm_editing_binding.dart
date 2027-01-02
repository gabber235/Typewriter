import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A view lease into shared form work. Detach never saves or discards edits.
final class RealmEditingBinding extends ChangeNotifier {
  RealmEditingBinding(
    this.workspace,
    this.resource,
    this.editingGroup, {
    this.alsoIn = const [],
  }) {
    control = workspace.workspace.group(editingGroup);
    control.addListener(_updated);
  }
  final RealmEditing workspace;
  late final EditGroupControl<AuthoringDocument, RealmPreparedEdit> control;
  final skir.ResourceId resource;
  final EditGroupId editingGroup;

  /// The other resources that take over every field that changes in
  /// [resource], in the same step, so one undo brings all of them back.
  final List<skir.ResourceId> alsoIn;
  var _detached = false;
  String? _message;
  AuthoringDocument get document => workspace.document;
  EditGroupPhase<AuthoringDocument>? get phase =>
      workspace.state.groups[editingGroup]?.phase;
  String? get status => _message;
  bool get dirty => control.state.hasWork;
  bool get saving => phase?.active ?? false;
  bool get blocked => !control.canEdit;
  bool get hasSubmittedWork => control.state.hasSubmittedWork;
  List<EditGroup<AuthoringDocument>> get relatedGroups => workspace
      .state
      .groups
      .values
      .where(
        (group) =>
            group.resources.contains(resource) && group.id != editingGroup,
      )
      .toList(growable: false);

  /// A null answer belongs to a former view or revision. An empty list is
  /// a current answer and removes any sections that no longer apply.
  Future<List<skir.InspectorSection>?> inspect(
    AuthoredResourceCommands commands, {
    skir.InspectorExpansion? expand,
  }) async {
    if (_detached) return null;
    final capture = workspace.captureOperationContext();
    final result = await commands.inspectResource(
      skir.InspectResourceRequest(
        subject: resource,
        catalog: capture.document.generation,
        revision: capture.revision,
        context: capture.context,
        expand: expand,
      ),
    );
    if (_detached || workspace.workspace.revision != capture.revision) {
      return null;
    }
    switch (result) {
      case skir.InspectResourceResult_resolvedWrapper(:final value):
        if (value.revision != capture.revision) {
          throw StateError(
            "The inspector response belongs to a different edit",
          );
        }
        return value.sections.toList(growable: false);
      case skir.InspectResourceResult_staleObservationErrorWrapper():
      case skir.InspectResourceResult_catalogChangedErrorWrapper():
        await workspace.refreshConfirmed();
        return null;
      case skir.InspectResourceResult_permissionDeniedErrorWrapper():
        throw StateError("You cannot inspect this resource");
      default:
        throw StateError("Unable to load inspector sections");
    }
  }

  /// Keep the change in this inspector's group even when the realm edits
  /// a related resource. Capture the working view before awaiting a preview.
  Future<EditStageResult> changeConfiguration(
    AuthoredResourceCommands commands,
    skir.InspectorSectionId section,
    skir.ValuePath path,
    skir.ConfigurationChange change,
  ) {
    final capture = workspace.captureOperationContext();
    final invocation = captureResourceOperationInvocation(
      document: capture.document,
      targets: [resource],
    );
    return prepare(
      label: switch (change) {
        skir.ConfigurationChange.unset => "Reset override",
        skir.ConfigurationChange.remove => "Remove configuration",
        skir.ConfigurationChange_newSetWrapper() => "New configuration",
        _ => "Set override",
      },
      from: capture.document,
      apply: (draft) async {
        final response = await commands.prepareAuthoringAction(
          skir.PrepareAuthoringActionRequest(
            invocation: invocation,
            context: capture.context,
            inputRevision: capture.revision,
            action: skir.AuthoringAction.createConfiguration(
              style: section.subjectType,
              field: path,
              change: change,
            ),
          ),
        );
        if (_detached || workspace.workspace.revision != capture.revision) {
          throw const EditPreparationFailure(
            "The inspector changed. Review the current value and try again.",
          );
        }
        switch (response) {
          case skir.AuthoringActionResult_previewWrapper(:final value):
            if (value.invocationId != invocation.invocationId ||
                value.inputRevision != capture.revision ||
                value.consequence != null) {
              throw const EditPreparationFailure(
                "This preview does not match the requested change.",
              );
            }
            draft.applyPrepared(value.edit);
          case skir.AuthoringActionResult_invalidErrorWrapper(:final value):
          case skir.AuthoringActionResult_permissionDeniedErrorWrapper(
            :final value,
          ):
          case skir.AuthoringActionResult_unavailableErrorWrapper(:final value):
          case skir.AuthoringActionResult_failedErrorWrapper(:final value):
            throw EditPreparationFailure(
              value.diagnostics.map((item) => item.message).join("\n"),
            );
          case skir.AuthoringActionResult_staleObservationErrorWrapper():
          case skir.AuthoringActionResult_catalogChangedErrorWrapper():
            await workspace.refreshConfirmed();
            throw const EditPreparationFailure(
              "The realm changed. Review the current value and try again.",
            );
          default:
            throw const EditPreparationFailure(
              "The realm could not prepare this override.",
            );
        }
      },
    );
  }

  void _takeOver(AuthoringEdit edit, skir.AuthoringRecord? before) {
    if (alsoIn.isEmpty) return;
    final now = edit.resource(resource);
    final catalog = edit.catalog;
    if (before == null || now == null || catalog == null) return;
    for (final field in catalog.fieldsInEffect(now)) {
      final stored = now.authoredField(field.name);
      if (before.authoredField(field.name) == stored) continue;
      final path = editorRootPath.field(field.name);
      final type = catalog.valueTypeAt(now.configuration, path);
      for (final other in alsoIn) {
        final record = edit.resource(other);
        if (record == null ||
            type == null ||
            catalog.valueTypeAt(record.configuration, path) != type) {
          continue;
        }
        edit.set(
          skir.ValueLocation(resource: other, path: path),
          stored ?? field.value,
        );
      }
    }
  }

  EditStageResult edit({
    required String label,
    required void Function(AuthoringEdit edit) apply,
    AuthoringDocument? from,
  }) {
    if (_detached) {
      return const EditStageResult.rejected("This editor is closed", null);
    }
    final result = workspace.edit(
      label: label,
      group: editingGroup,
      apply: (edit) {
        final before = edit.resource(resource);
        apply(edit);
        _takeOver(edit, before);
      },
      from: from,
    );
    _message = result is EditStageRejected ? result.message : null;
    _updated();
    return result;
  }

  /// Prepares initialization privately, then validates its observations at publish.
  Future<EditStageResult> prepare({
    required String label,
    required Future<void> Function(AuthoringEdit edit) apply,
    AuthoringDocument? from,
  }) async {
    if (_detached || blocked) {
      return const EditStageResult.rejected("The editor is unavailable", null);
    }
    final result = await workspace.prepare(
      label: label,
      group: editingGroup,
      from: from,
      apply: (operation) async {
        final before = operation.resource(resource);
        await apply(operation);
        _takeOver(operation, before);
        if (_detached) throw StateError("This editor is closed");
      },
    );
    _message = result is EditStageRejected ? result.message : null;
    _updated();
    return result;
  }

  EditStageResult stagePrepared({
    required String label,
    required skir.PreparedEdit edit,
  }) {
    if (_detached || blocked) {
      return const EditStageResult.rejected("The editor is unavailable", null);
    }
    final result = workspace.stagePrepared(
      group: editingGroup,
      label: label,
      edit: edit,
    );
    _message = result is EditStageRejected ? result.message : null;
    _updated();
    return result;
  }

  Future<void> save() => control.apply();
  bool discard() {
    _message = null;
    return control.discard();
  }

  void reportStatus(String message) {
    _message = message;
    _updated();
  }

  void _updated() {
    if (!_detached) notifyListeners();
  }

  void detach() => dispose();
  @override
  void dispose() {
    if (_detached) return;
    _detached = true;
    control
      ..removeListener(_updated)
      ..dispose();
    super.dispose();
  }
}
