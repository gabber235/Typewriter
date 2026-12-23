import "package:typewriter_panel/typewriter_panel.dart";

part "edit_model.freezed.dart";

/// Domain semantics used to rebuild and validate an editing workspace.
///
/// Observation admission defines freshness and contract consistency. Replay
/// describes an edit against a new baseline, while semantic read witnesses
/// expose dependencies on preceding local edits. Implementations supply these
/// rules without owning timers, reservations, or request delivery.
abstract interface class EditModel<S, E> {
  EditObservationResult<S> acceptObservation(S known, S incoming);
  bool sameContract(S left, S right);
  bool isAvailable(S observation);
  EditReplay<S, E> replay(S onto, E edit);
  Iterable<EditRead<S>> reads(E edit);
  Set<Object> resources(S before, S after);
  bool hasEffect(S baseline, List<E> edits);
  List<EditorDiagnostic> validateCommit(S proposed);
  S publish(S observation, int revision);
  bool overlaps(E edit, Object interaction);
}

/// A captured semantic fact. Display reads never create these witnesses.
abstract interface class EditRead<S> {
  bool matches(S observation);
  bool differs(S before, S after);
}

/// Adapts an editing workspace to its actual persistence boundary.
///
/// Reservations must cover the resources that preparation can capture. The
/// workspace observes under that reservation before [prepare] freezes a request.
/// [prepare] settles every save from its reply. [refresh] reads the saved
/// values for a review, a reload, or a baseline a newer observation and a
/// reply both claim.
abstract interface class EditPersistence<S, E> {
  Set<Object> reservationsFor(Iterable<E> pendingEdits);
  Future<S> observeForCommit(S known);
  PreparedCommit<EditSettlement<S>> prepare(EditCapture<S, E> capture);
  Future<S> refresh();
}

enum EditReplayKind {
  applicable,
  satisfied,
  conflict,
  invalid,
  contractChanged,
  resourceMissing,
}

@freezed
abstract class EditReplay<S, E> with _$EditReplay<S, E> {
  const factory EditReplay({
    required EditReplayKind kind,
    required S observation,
    required E edit,
    @Default([]) List<EditorDiagnostic> diagnostics,
    EditConflictEvidence? conflict,
    Object? missing,
    Object? cause,
  }) = _EditReplay<S, E>;
}

enum EditObservationKind { accepted, stale, inconsistent }

@freezed
abstract class EditObservationResult<S> with _$EditObservationResult<S> {
  const factory EditObservationResult({
    required EditObservationKind kind,
    required S observation,
    String? message,
    @Default(true) bool changed,
  }) = _EditObservationResult<S>;
}

@freezed
abstract class EditCapture<S, E> with _$EditCapture<S, E> {
  const factory EditCapture({
    required EditGroupId group,
    required String label,
    required S baseline,
    required S proposed,
    required List<E> edits,
    required Set<int> operations,
  }) = _EditCapture<S, E>;
}

@freezed
sealed class EditSettlement<S> with _$EditSettlement<S> {
  /// The persistence saved the edit; [observation] is the saved state its
  /// reply carried. It is null when that state is under a contract the
  /// request could not read, as a Realm reply under a newer catalog; the
  /// persistence's next observation then brings the state.
  const factory EditSettlement.confirmed(S? observation) = EditConfirmed<S>;
  const factory EditSettlement.conflict({
    required EditConflictEvidence evidence,
    S? observation,
  }) = EditConflict<S>;
  const factory EditSettlement.rejected({
    @Default([]) List<EditorDiagnostic> diagnostics,
    Object? cause,
    @Default(false) bool contractChanged,
  }) = EditRejected<S>;
}

@freezed
abstract class EditGroupId with _$EditGroupId {
  const factory EditGroupId(int value) = _EditGroupId;
}

@freezed
sealed class EditGroupPhase<S> with _$EditGroupPhase<S> {
  const factory EditGroupPhase.dirty() = EditGroupDirty<S>;
  const factory EditGroupPhase.awaitingDependency(Set<EditGroupId> groups) =
      EditGroupAwaitingDependency<S>;

  /// The group's submission is on its way: sending, or waiting to send the
  /// same request again because nothing answered it yet.
  const factory EditGroupPhase.saving() = EditGroupSaving<S>;
  const factory EditGroupPhase.conflict(
    String message,
    EditConflictEvidence? evidence,
  ) = EditGroupConflict<S>;
  const factory EditGroupPhase.rejected(String message, Object? cause) =
      EditGroupRejected<S>;
  const factory EditGroupPhase.contractChanged() = EditGroupContractChanged<S>;

  /// The group's submission may have landed and it does not resend on its
  /// own: an Apply waits for Retry, the submission cannot replay, or the
  /// service no longer knows and Retry or Refresh reads what is saved first.
  const factory EditGroupPhase.uncertain(Object cause) = EditGroupUncertain<S>;
  const factory EditGroupPhase.repeatedContention(
    int attempts,
    EditConflictEvidence? evidence,
  ) = EditGroupRepeatedContention<S>;
  const factory EditGroupPhase.resourceMissing(Object resource, S proposal) =
      EditGroupResourceMissing<S>;

  const EditGroupPhase._();
  bool get blocked =>
      this is! EditGroupDirty<S> &&
      this is! EditGroupAwaitingDependency<S> &&
      this is! EditGroupSaving<S>;
  bool get submitted =>
      this is EditGroupSaving<S> || this is EditGroupUncertain<S>;

  /// Applying changes, including resending an unanswered save, is normal
  /// progress.
  bool get active => switch (this) {
    EditGroupSaving() => true,
    _ => false,
  };

  /// Submission locks protect delivery independently of user recovery needs.
  bool get needsAttention => blocked && !active;

  /// The user decides between this group's work and the saved values, which
  /// the workspace reads again for that decision.
  bool get needsReview => switch (this) {
    EditGroupConflict() ||
    EditGroupResourceMissing() ||
    EditGroupRepeatedContention() => true,
    EditGroupDirty() ||
    EditGroupAwaitingDependency() ||
    EditGroupSaving() ||
    EditGroupRejected() ||
    EditGroupContractChanged() ||
    EditGroupUncertain() => false,
  };

  String get message => switch (this) {
    EditGroupDirty() => "Changes await applying",
    EditGroupAwaitingDependency() =>
      "Waiting for related pending changes. Apply or discard that work first",
    EditGroupSaving() => "Applying",
    EditGroupConflict(:final message) ||
    EditGroupRejected(:final message) => message,
    EditGroupContractChanged() =>
      "The editor contract changed. Review or discard pending work",
    EditGroupRepeatedContention() =>
      "The resource changed repeatedly. Retry when other edits stop",
    EditGroupUncertain() => "The outcome is unknown. Local work is retained",
    EditGroupResourceMissing() =>
      "The resource was removed. Its proposal is retained for comparison",
  };
}

enum EditWriteAdmission {
  allowWhileSending,
  allowWhileSubmitted,
  lockWhileSubmitted,
}

enum EditRepairAdmission { preserveBlockedIntent, acceptCorrections }

enum EditObservationAdmission { rebase, reviewChanges }

@freezed
abstract class EditGroup<S> with _$EditGroup<S> {
  const factory EditGroup({
    required EditGroupId id,
    required String label,
    required EditorCommitPolicy policy,
    required EditGroupPhase<S> phase,
    required Set<Object> resources,
    required int operationCount,
    required S original,
  }) = _EditGroup<S>;
}

@freezed
abstract class EditingState<S> with _$EditingState<S> {
  const factory EditingState({
    S? confirmed,
    S? working,
    @Default({}) Map<EditGroupId, EditGroup<S>> groups,
    Object? failure,
    @Default(true) bool available,
  }) = _EditingState<S>;
}

@freezed
sealed class EditStageResult with _$EditStageResult {
  const factory EditStageResult.staged(EditGroupId group) = EditStaged;
  const factory EditStageResult.unchanged() = EditUnchanged;
  const factory EditStageResult.rejected(String message, Object? cause) =
      EditStageRejected;

  const EditStageResult._();
  void requireAccepted() {
    if (this case EditStageRejected(:final message)) throw StateError(message);
  }
}

extension EditStagePresentation on EditStageResult {
  void report(BuildContext context) {
    if (this case EditStageRejected(:final message)) {
      showErrorSnackBar(context, message);
    }
  }
}

/// Controls the journal operations admitted to one atomic submission.
enum EditCommitAdmission {
  completeGroup,
  applicableOperations,

  /// Resource operations consume the precise prior draft operations they read.
  /// Unrelated journal work retains its original group and save policy.
  requiredDependencies,
}

/// An expected preparation rejection, retaining diagnostics for all consumers.
final class EditPreparationFailure implements Exception {
  const EditPreparationFailure(this.message, [this.diagnostics = const []]);
  final String message;
  final List<EditorDiagnostic> diagnostics;
  @override
  String toString() => message;
}

/// Domain evidence retained by the workspace without interpreting its protocol.
abstract interface class EditConflictEvidence {
  List<EditorDiagnostic> get diagnostics;
}

/// Captures one unsent group against its preceding journal state for review.
@freezed
abstract class EditGroupReview<S, E> with _$EditGroupReview<S, E> {
  const factory EditGroupReview({
    required S saved,
    required S original,
    required S beforeGroup,
    required S proposal,
    required Set<int> operations,
    required List<E> edits,
    @Default([]) List<EditConflictEvidence> conflicts,
    @Default([]) List<EditorDiagnostic> diagnostics,
  }) = _EditGroupReview<S, E>;
}

/// The review of one group in a phase that [EditGroupPhase.needsReview]:
/// its unsent work against the saved values last read for it.
///
/// A review is [EditReview.reading] while the saved values are read again;
/// the previous review stays for comparison meanwhile. A failed read keeps no
/// review, only its failure, so nothing is resolved against values that were
/// not read.
@freezed
sealed class EditReview<R> with _$EditReview<R> {
  const factory EditReview.reading([R? previous]) = EditReviewReading<R>;
  const factory EditReview.ready(R value) = EditReviewReady<R>;
  const factory EditReview.failed(Object error, StackTrace stackTrace) =
      EditReviewFailed<R>;

  const EditReview._();

  /// The review to compare against: the ready one, or the previous one while
  /// the saved values are read again.
  R? get comparison => switch (this) {
    EditReviewReading(:final previous) => previous,
    EditReviewReady(:final value) => value,
    EditReviewFailed() => null,
  };

  /// This review with its value converted by [convert], such as into the
  /// review of one domain.
  EditReview<T> convert<T>(T Function(R value) convert) => switch (this) {
    EditReviewReading(:final previous) => EditReview.reading(
      previous == null ? null : convert(previous),
    ),
    EditReviewReady(:final value) => EditReview.ready(convert(value)),
    EditReviewFailed(:final error, :final stackTrace) => EditReview.failed(
      error,
      stackTrace,
    ),
  };
}
