import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_undo.g.dart";

/// A step through what one author saved: back over their latest change, or
/// forward over the change they took back last.
enum HistoryStep {
  undo("Undo"),
  redo("Redo");

  const HistoryStep(this.label);
  final String label;
}

/// The commits a Realm remembers and the request that reverses one of them.
final class RealmHistory {
  const RealmHistory({
    required this.author,
    required this.read,
    required this.undo,
  });

  /// Who the Realm records for the saves of this panel.
  final skir.PrincipalId Function() author;
  final Future<skir.QueryAuthoringHistoryResponse> Function(
    skir.QueryAuthoringHistoryRequest,
  )
  read;
  final PreparedCommit<skir.UndoAuthoringCommitResponse> Function(
    skir.UndoAuthoringCommitRequest, {
    required Set<skir.ResourceId> resources,
  })
  undo;
}

@riverpod
RealmHistory realmHistory(Ref ref, AuthoringScope scope) {
  AuthoringSession session() => ref.read(
    authoringSessionProvider(scope.organizationId, scope.realmId).notifier,
  );
  return RealmHistory(
    author: () => skir.PrincipalId(
      kind: "user",
      id: ref.read(resourceSessionProvider).requireUserId(),
    ),
    read: (request) => session().readHistory(request),
    undo: (request, {required resources}) =>
        session().prepareUndo(request, resources: resources),
  );
}

@riverpod
RealmUndo realmUndo(Ref ref, AuthoringScope scope) => RealmUndo._(ref, scope);

/// Takes the changes this user saved back, and does them again.
///
/// The Realm owns the history, so an undo works after a reload and in another
/// tab, and it puts back what only the Realm knows: the references of a
/// formula and the identity and place of a row.
final class RealmUndo {
  RealmUndo._(this._ref, this._scope);

  final Ref _ref;
  final AuthoringScope _scope;
  Future<void> _last = Future.value();

  /// Takes [step] after the steps asked for before it, and shows what the
  /// Realm then holds. Edits that save on their own are saved first, so the
  /// latest change is the one the user made last. Returns why nothing was
  /// done, or null once it is done. Throws a [SubmissionException] when the
  /// Realm did not answer.
  Future<String?> take(HistoryStep step) =>
      _next((editing, history) => _take(step, editing, history));

  /// Brings back [resources], which this user deleted in one step, and leaves
  /// what they changed since. It waits its turn and answers like [take].
  Future<String?> takeBackDeletion(Set<skir.ResourceId> resources) =>
      _next((editing, history) async {
        final work = _ref.read(localWorkControllerProvider);
        if (editing.state.confirmed == null) await editing.refreshConfirmed();
        final saved = await editing.saveAutomatic();
        final author = history.author();
        final commit = await _find(
          history,
          (commits, {required complete}) =>
              commits.deletionOf(resources, by: author, complete: complete),
        );
        if (commit == null) return saved ? _forgotten : _notSaved;
        return history.reverse(
          commit.id,
          step: HistoryStep.undo,
          resources: commit.resources,
          editing: editing,
          work: work,
        );
      });

  Future<String?> _next(_HistoryRequest request) {
    final taken = _last.then((_) => _withEditing(request));
    _last = taken.then((_) {}, onError: (Object _) {});
    return taken;
  }

  Future<String?> _withEditing(_HistoryRequest request) async {
    if (!_ref.mounted) return null;
    // A save can outlive the editor that started it. History also needs
    // its provider while the request reads pages and prepares the reversal.
    final alive = _ref.keepAlive();
    final history = _ref.listen(realmHistoryProvider(_scope), (_, _) {});
    final lease = _ref.listen(realmEditingProvider(_scope), (_, _) {});
    try {
      return await request(lease.read(), history.read());
    } finally {
      lease.close();
      history.close();
      alive.close();
    }
  }

  Future<String?> _take(
    HistoryStep step,
    RealmEditing editing,
    RealmHistory history,
  ) async {
    final work = _ref.read(localWorkControllerProvider);
    if (editing.state.confirmed == null) await editing.refreshConfirmed();
    if (!await editing.saveAutomatic()) {
      return _notSaved;
    }
    if (editing.state.confirmed?.window == null) return _notLoaded;
    final author = history.author();
    final commit = await _find(
      history,
      (commits, {required complete}) =>
          commits.stepOf(author, step, complete: complete),
    );
    if (commit == null) return "There is nothing to ${step.name}";
    return history.reverse(
      commit.id,
      step: step,
      resources: commit.resources,
      editing: editing,
      work: work,
    );
  }

  /// The commit [search] finds in the history, read as far back as it asks.
  Future<skir.AuthoringCommit?> _find(
    RealmHistory history,
    HistoryStepResult Function(
      List<skir.AuthoringCommit> commits, {
      required bool complete,
    })
    search,
  ) async {
    const page = 50;
    final commits = <skir.AuthoringCommit>[];
    while (true) {
      final response = await history.read(
        skir.QueryAuthoringHistoryRequest(
          before: commits.lastOrNull?.position,
          limit: page,
        ),
      );
      if (response is! skir.QueryAuthoringHistoryResponse_commitsWrapper) {
        throw ApiException.internalServerError();
      }
      commits.addAll(response.value);
      final complete = response.value.length < page;
      switch (search(commits, complete: complete)) {
        case HistoryStepFound(:final commit):
          return commit;
        case HistoryStepNeedsOlder() when !complete:
          continue;
        case HistoryStepNeedsOlder() || HistoryStepNone():
          return null;
      }
    }
  }
}

typedef _HistoryRequest = Future<String?> Function(
  RealmEditing editing,
  RealmHistory history,
);

const _notLoaded = "The Realm is not loaded yet";
const _notSaved =
    "Your latest change is not saved yet. Save or discard it first";
const _forgotten = "The Realm no longer remembers this change";

extension on skir.AuthoringCommit {
  Set<skir.ResourceId> get resources => {
    for (final change in changes) change.at.resource,
  };

  Set<skir.ResourceId> get deleted => {
    for (final change in changes)
      if (change.change case skir.SavedChangeKind_resourceWrapper(
        value: skir.SavedResourceChange(before: _?, after: null),
      ))
        change.at.resource,
  };
}

extension CommitReversal on RealmHistory {
  /// Reverses [commit], which changed [resources], and shows in [editing] what
  /// the Realm then holds. Returns why it was not, in the words of [step], or
  /// null once it is. Throws a [SubmissionException] when the Realm did not
  /// answer.
  Future<String?> reverse(
    skir.AuthoringCommitId commit, {
    required HistoryStep step,
    required Set<skir.ResourceId> resources,
    required RealmEditing editing,
    required LocalWorkCommands work,
  }) async {
    final window = editing.state.confirmed?.window;
    if (window == null) return _notLoaded;
    final response = await work.execute(
      undo(
        skir.UndoAuthoringCommitRequest(
          commit: commit,
          submission: skir.EditSubmission(
            key: uuid.v4(),
            window: window,
            initiatedBy: null,
            participants: const [],
            // The workspace reads the whole state below, in order with the
            // other reads.
            reply: skir.AuthoringScope.wrapResources(const []),
          ),
        ),
        resources: resources,
      ),
    );
    await editing.refreshConfirmed();
    return switch (response) {
      skir.UndoAuthoringCommitResponse_committedWrapper() => null,
      skir.UndoAuthoringCommitResponse_undoConflictErrorWrapper(:final value)
          when value.isNotEmpty =>
        "Cannot ${step.name}: ${value.first.describe(editing.document)}",
      _ => response.rejectionMessage,
    };
  }
}

/// What the commits read so far say about a [HistoryStep].
sealed class HistoryStepResult {
  const HistoryStepResult();
}

final class HistoryStepFound extends HistoryStepResult {
  const HistoryStepFound(this.commit);

  /// The commit whose undo is the step.
  final skir.AuthoringCommit commit;
}

/// The answer depends on commits before those read.
final class HistoryStepNeedsOlder extends HistoryStepResult {
  const HistoryStepNeedsOlder();
}

final class HistoryStepNone extends HistoryStepResult {
  const HistoryStepNone();
}

extension AuthoringHistorySteps on List<skir.AuthoringCommit> {
  /// The latest commit [by] this author that deleted all [resources], in these
  /// commits, newest first and [complete] when the Realm remembers no older
  /// ones.
  HistoryStepResult deletionOf(
    Set<skir.ResourceId> resources, {
    required skir.PrincipalId by,
    required bool complete,
  }) {
    for (final commit in this) {
      if (commit.actor.principal == by &&
          commit.deleted.containsAll(resources)) {
        return HistoryStepFound(commit);
      }
    }
    return complete ? const HistoryStepNone() : const HistoryStepNeedsOlder();
  }

  /// The commit of [author] that [step] reverses, in these commits, newest
  /// first and [complete] when the Realm remembers no older ones.
  ///
  /// Undoing an undo is the redo, so a chain of undoes says by its length
  /// whether its newest commit did the change or took it back. A step skips
  /// what was undone since and saves that changed nothing. A new change ends
  /// what can be done again.
  HistoryStepResult stepOf(
    skir.PrincipalId author,
    HistoryStep step, {
    required bool complete,
  }) {
    final byId = {for (final commit in this) commit.id: commit};
    final undone = {for (final commit in this) ?commit.undoes};
    for (final commit in this) {
      if (commit.actor.principal != author || commit.changes.isEmpty) continue;
      if (commit.undoes == null && step == HistoryStep.redo) {
        return const HistoryStepNone();
      }
      if (undone.contains(commit.id)) continue;
      var takesBack = false;
      skir.AuthoringCommit? link = commit;
      while (link?.undoes != null) {
        final target = link!.undoes!;
        takesBack = !takesBack;
        link = byId[target];
        // A forgotten commit counts as the change itself.
        if (link == null && !complete) return const HistoryStepNeedsOlder();
      }
      if (takesBack == (step == HistoryStep.redo)) {
        return HistoryStepFound(commit);
      }
    }
    return complete ? const HistoryStepNone() : const HistoryStepNeedsOlder();
  }
}

extension SavedPlaceMessaging on skir.ValueLocation {
  /// This place as [document] shows it, such as "title of Atlas".
  String describeIn(AuthoringDocument document) {
    final record = document.resource(resource);
    final name = record == null
        ? "a removed resource"
        : document.catalog.appearanceOf(record).label;
    final field = path.segments
        .whereType<skir.PathSegment_fieldWrapper>()
        .lastOrNull
        ?.value
        .name;
    return field == null ? name : "$field of $name";
  }
}

extension UndoConflictMessaging on skir.UndoConflict {
  /// What stands in the way, naming the place as [document] shows it.
  String describe(AuthoringDocument document) {
    final place = at.describeIn(document);
    return switch (obstacle) {
      skir.UndoObstacle_changedByWrapper() => "$place was changed since",
      skir.UndoObstacle.reliedOn => "$place relies on it now",
      _ => "$place no longer holds what the change left",
    };
  }
}

extension UndoAuthoringCommitResponseMessaging
    on skir.UndoAuthoringCommitResponse {
  String get rejectionMessage => switch (this) {
    skir.UndoAuthoringCommitResponse_undoConflictErrorWrapper() =>
      "Something this change touched was changed since",
    skir.UndoAuthoringCommitResponse.historyUnavailableError => _forgotten,
    skir.UndoAuthoringCommitResponse_rejectedErrorWrapper(:final value) =>
      value.rejectionMessage,
    skir.UndoAuthoringCommitResponse.forbiddenError =>
      "You may only undo your own changes",
    skir.UndoAuthoringCommitResponse.unknownSubmissionError =>
      "The Realm can no longer tell whether this was undone. Check the "
          "current value before trying again",
    skir.UndoAuthoringCommitResponse_alreadyUndoneErrorWrapper() =>
      "This change was already undone",
    _ => "The operation was rejected",
  };
}
