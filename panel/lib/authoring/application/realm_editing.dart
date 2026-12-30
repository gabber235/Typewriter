import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Adapts Realm authoring commands to the shared [EditingWorkspace] journal.
///
/// The workspace owns confirmed state, ordered local groups, replay, and delivery.
/// Each operation builds an [AuthoringEdit] branch with original fact evidence,
/// then stages its intent into that journal. Resource bindings are view leases;
/// closing an editor does not decide the lifetime of its pending work.
/// [captureOperationContext] pairs the confirmed saved identity with the current
/// local overlay for Realm operation preparation without awaiting between reads.
final class RealmEditing implements Listenable {
  RealmEditing({
    required RealmEditPersistence persistence,
    required LocalWorkCommands submissions,
    AuthoringDocument? initial,
    EditorDelayScheduler scheduler = const TimerEditorDelayScheduler(),
  }) : workspace = EditingWorkspace<AuthoringDocument, RealmPreparedEdit>(
         model: const RealmEditModel(),
         persistence: persistence,
         submissions: submissions,
         initial: initial,
         scheduler: scheduler,
       );
  RealmEditing.fromWorkspace(this.workspace);
  final EditingWorkspace<AuthoringDocument, RealmPreparedEdit> workspace;
  EditingState<AuthoringDocument> get state => workspace.state;
  AuthoringDocument get document => workspace.document;
  bool get hasPendingWork => workspace.hasPendingWork;

  /// Captures both sides without awaiting, so an autosave cannot split the pair.
  OperationWorkspaceCapture captureOperationContext() {
    final confirmed = workspace.confirmed;
    final working = workspace.document;
    final observation = confirmed.confirmedObservation;
    if (observation == null || observation.value.isEmpty) {
      throw StateError("The saved authoring observation is unavailable");
    }
    if (working.generation != confirmed.generation) {
      throw StateError("The editor catalog changed");
    }
    return OperationWorkspaceCapture(
      document: working,
      revision: workspace.revision,
      context: skir.OperationWorkingContext(
        confirmedObservation: observation,
        overlay: skir.OperationWorkingOverlay(
          upserts: [
            for (final entry in working.entries.entries)
              if (confirmed.resource(entry.key) != entry.value.content)
                skir.OperationResourceUpsert(
                  resource: entry.key,
                  content: entry.value.content,
                ),
          ],
          removals: [
            for (final id in confirmed.entries.keys)
              if (!working.entries.containsKey(id)) id,
          ],
        ),
      ),
    );
  }

  RealmEditingBinding attach(
    skir.ResourceId resource, {
    EditorCommitPolicy policy = EditorCommitPolicy.autosaveChanges,
  }) => RealmEditingBinding(
    this,
    resource,
    workspace.createGroup(
      label: "Edit ${resource.value}",
      // The same resource can be open with and without an apply button.
      key: (resource, policy),
      policy: policy,
    ),
  );

  /// Edits [resources] as one: what changes in the first changes in all.
  RealmEditingBinding attachTogether(List<skir.ResourceId> resources) =>
      RealmEditingBinding(
        this,
        resources.first,
        workspace.createGroup(
          label: "Change ${resources.length} together",
          key: EqualUnmodifiableListView(resources),
          policy: EditorCommitPolicy.autosaveChanges,
        ),
        alsoIn: resources.skip(1).toList(growable: false),
      );

  /// Whether an edit has a document to change that is the saved one's kind.
  bool get canChange =>
      workspace.state.working != null &&
      workspace.state.confirmed != null &&
      workspace.model.sameContract(
        workspace.state.confirmed!,
        workspace.state.working!,
      );

  EditStageResult edit({
    required String label,
    required void Function(AuthoringEdit edit) apply,
    EditorCommitPolicy policy = EditorCommitPolicy.autosaveChanges,
    EditGroupId? group,
    AuthoringDocument? from,
  }) {
    final id =
        group ??
        workspace.createGroup(
          label: label,
          policy: policy,
          lifetime: EditGroupLifetime.operation,
        );
    try {
      if (!workspace.canEdit(id)) {
        return const EditStageResult.rejected("Authoring is not ready", null);
      }
      final branch = AuthoringEdit.fromDocument(from ?? document);
      apply(branch);
      branch.requireValid();
      return workspace.stage(id, branch.capture(), label: label);
    } on Object catch (error) {
      return EditStageResult.rejected(error.toString(), error);
    } finally {
      if (group == null) workspace.retireIdleGroups();
    }
  }

  Future<EditStageResult> prepare({
    required String label,
    required Future<void> Function(AuthoringEdit edit) apply,
    EditorCommitPolicy policy = EditorCommitPolicy.autosaveChanges,
    EditGroupId? group,
    AuthoringDocument? from,
  }) async {
    final id =
        group ??
        workspace.createGroup(
          label: label,
          policy: policy,
          lifetime: EditGroupLifetime.operation,
        );
    try {
      return await workspace.prepare(
        id,
        (observation) async {
          final branch = AuthoringEdit.fromDocument(observation);
          await apply(branch);
          branch.requireValid();
          return branch.capture();
        },
        from: from,
        label: label,
      );
    } finally {
      if (group == null) workspace.retireIdleGroups();
    }
  }

  EditStageResult stagePrepared({
    required EditGroupId group,
    required String label,
    required skir.PreparedEdit edit,
  }) => this.edit(
    group: group,
    label: label,
    apply: (branch) => branch.applyPrepared(edit),
  );

  /// The conflict review of [id] while its group needs one. The workspace
  /// starts it when the group enters a conflict and reads the saved values
  /// the Realm reports as current for it; null while no review is needed.
  EditReview<AuthoringConflictReview>? conflictReview(EditGroupId id) =>
      workspace
          .reviewOf(id)
          ?.convert((review) => const RealmEditModel().review(id, review));

  /// Reads the saved values again for the conflict review of [id]; the
  /// result shows through [conflictReview].
  Future<void> refreshConflictReview(EditGroupId id) =>
      workspace.refreshReview(id);

  EditStageResult resolveConflict(
    AuthoringConflictReview reviewed,
    AuthoringConflictChoice choice,
  ) {
    try {
      if (workspace.applying) {
        return const EditStageResult.rejected(
          "Wait for the current save to finish",
          null,
        );
      }
      final current = workspace.inspectUnsubmitted(reviewed.group);
      if (!reviewed.matches(current)) {
        return const EditStageResult.rejected(
          "This was saved elsewhere again. Compare the new values",
          null,
        );
      }
      final replacement = switch (choice) {
        AuthoringConflictChoice.useSaved => null,
        AuthoringConflictChoice.keepMine =>
          const RealmEditModel().resolveReviewed(reviewed, current.beforeGroup),
      };
      return workspace.replaceUnsubmitted(
        reviewed.group,
        expectedOperations: reviewed.operations,
        expectedEdits: reviewed.edits,
        replacement: replacement,
      );
    } on Object catch (error) {
      return EditStageResult.rejected(
        error is EditPreparationFailure
            ? error.message
            : "These changes cannot be applied to the current saved values",
        error,
      );
    }
  }

  void acceptConfirmed(AuthoringDocument observation) =>
      workspace.acceptConfirmed(observation);

  /// Saves the edits that save on their own without waiting for their delay,
  /// and tells whether all of them are saved. Drafts the user applies stay.
  Future<bool> saveAutomatic() async {
    Iterable<EditGroup<AuthoringDocument>> waiting() => state.groups.values
        .where((group) => group.policy == EditorCommitPolicy.autosaveChanges);
    for (final group in waiting().toList()) {
      if (!group.phase.blocked) await workspace.save(group.id);
    }
    return waiting().isEmpty;
  }

  bool disposeEmptyGroup(EditGroupId id) => workspace.disposeEmptyGroup(id);
  bool hasWorkFor(skir.ResourceId resource) => workspace.hasWorkFor(resource);
  Future<void> refreshConfirmed() => workspace.refreshConfirmed();
  @override
  void addListener(VoidCallback listener) => workspace.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      workspace.removeListener(listener);
  void dispose() => workspace.dispose();
}
