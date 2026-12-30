import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "user_join_requests.freezed.dart";
part "user_join_requests.g.dart";

/// Local expiry of the requesting user's pending organization invitation.
///
/// Expiry is server supplied; local expiry only removes stale UI rows and does
/// not cancel the server request.
extension UserJoinRequestExpiry on skir.UserJoinRequest {
  /// Time remaining according to the local clock, clamped at zero.
  Duration get remainingDuration {
    final remaining = expiresAt.difference(clock.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// Whether this request should be hidden from active pending UI.
  bool get isExpired => remainingDuration == Duration.zero;

  /// How long the organization can still answer, in words.
  String get timeToAnswer => switch (remainingDuration) {
    final left when left.inDays > 1 =>
      "They have ${left.inDays} days to answer",
    final left when left.inDays == 1 => "They have 1 day to answer",
    final left when left.inHours > 1 =>
      "They have ${left.inHours} hours to answer",
    _ => "They have about an hour to answer",
  };
}

/// What an invite does for the person who uses it.
@freezed
sealed class JoinAnswer with _$JoinAnswer {
  /// Somebody in the organization still has to say yes.
  const factory JoinAnswer.asked(skir.UserJoinRequest request) = JoinAsked;

  /// The invite lets everybody in at once.
  const factory JoinAnswer.letIn(skir.AutoAcceptedMember member) = JoinLetIn;
}

/// Why an invite does nothing for the person who uses it.
enum JoinRefusal implements ToldFailure {
  /// It ran out, was used up or taken back, or never was one.
  gone("This invite no longer works. Ask for a new one."),
  alreadyMember("You are already in this organization."),
  alreadyAsked("You already asked to join. They still have to answer."),
  waitsForTooMany(
    "You already wait for ${UserJoinRequests.mostPending} answers. "
    "Take one back to ask somewhere else.",
  ),
  noRole("This invite gives a role that no longer exists. Ask for a new one.");

  const JoinRefusal(this.message);

  @override
  final String message;
}

/// The code in what a person pasted from an invite, or null when there is none.
///
/// People paste a whole link, a link that lost its beginning, or only the code.
String? joinCodeIn(String pasted) {
  final text = pasted.trim();
  if (text.isEmpty || text.contains(RegExp(r"\s"))) return null;
  final path = text.split(RegExp("[?#]")).first;
  if (!path.contains("/")) return path.nullIfEmpty;
  return RegExp(r"(?:^|/)join/([^/]+)/?$").firstMatch(path)?.group(1);
}

/// Owns the authenticated user's pending join request projection.
///
/// Snapshot and change events are reconciled by the user scoped sequence. A gap
/// invalidates the provider for a fresh snapshot. Mutations use operation
/// identities and classify uncertain responses through the shared mutation layer.
/// Cancellation is optimistic, but any failure restores the previous list and
/// invalidates the stream so recovery uses server state.
@riverpod
class UserJoinRequests extends _$UserJoinRequests {
  final _sequenceState = SequencedCollection<List<skir.UserJoinRequest>>();

  @override
  Stream<List<skir.UserJoinRequest>> build() => ref.watchSignedIn(
    signedOut: const [],
    (userId) =>
        skir.WatchUserJoinRequestsRequest().watch<List<skir.UserJoinRequest>>(
          ref,
          userId: userId,
          snapshot: (response) =>
              _userJoinRequestSnapshot(response).values.toList(),
          reduce: _reduceUserJoinRequests,
          reconciliation: ProjectionReconciliation.sequenced(
            snapshotSequence: (response) =>
                _userJoinRequestSnapshot(response).sequence,
            eventSequence: (event) => event.sequence,
            sequenceState: _sequenceState,
          ),
        ),
  );

  /// The most answers a person can wait for at once.
  static const mostPending = 5;

  /// Uses the invite with [code], see [joinCodeIn]. It throws a [JoinRefusal]
  /// when the invite does nothing for this person. It works without the pending
  /// requests, which then load again to show the new one.
  Future<JoinAnswer> requestToJoin(String code, {ToldFailures? told}) async {
    final userId = await ref.read(userIdProvider.future);
    if (userId == null) {
      throw ApiException.notAuthenticated();
    }

    final codeId = skir.recordId("organization_join_code:$code");

    final request = skir.SubmitUserJoinRequestRequest(code: codeId);

    final response = await ref.mutateSkir(
      request.operation(userId: userId),
      label: "Request membership",
      told: told,
    );

    switch (response) {
      case skir.SubmitUserJoinRequestResponse_unknown():
        throw ApiException.unknownResponseMessage();
      case skir.SubmitUserJoinRequestResponse_codeNotFoundErrorWrapper():
        throw JoinRefusal.gone;
      case skir.SubmitUserJoinRequestResponse_internalErrorWrapper():
        throw ApiException.internalServerError();
      case skir.SubmitUserJoinRequestResponse_invalidRecordIdErrorWrapper(
        :final value,
      ):
        throw ApiException.invalidRecordId(value);
      case skir.SubmitUserJoinRequestResponse_alreadyMemberErrorWrapper():
        throw JoinRefusal.alreadyMember;
      case skir.SubmitUserJoinRequestResponse_noAssignableRolesErrorWrapper():
        throw JoinRefusal.noRole;
      case skir.SubmitUserJoinRequestResponse_maxPendingRequestsErrorWrapper():
        throw JoinRefusal.waitsForTooMany;
      case skir.SubmitUserJoinRequestResponse_pendingRequestExistsErrorWrapper():
        throw JoinRefusal.alreadyAsked;
      case skir.SubmitUserJoinRequestResponse_requestMadeWrapper(:final value):
        _applyEvent(value.event);
        return JoinAnswer.asked(value.request);
      case skir.SubmitUserJoinRequestResponse_autoAcceptedWrapper(:final value):
        return JoinAnswer.letIn(value.member);
    }
  }

  /// Cancels one pending request with an optimistic local removal.
  ///
  /// The prior projection is restored when the mutation fails, then the stream is
  /// invalidated to reconcile any concurrent server decision.
  Future<void> cancelRequest(
    skir.RecordId requestId, {
    ToldFailures? told,
  }) async {
    final userId = await ref.read(userIdProvider.future);
    if (userId == null) {
      throw ApiException.notAuthenticated();
    }

    state.ensureReady();
    final previousState = state;

    state = AsyncValue.data(
      state.requireValue.where((r) => r.requestId != requestId).toList(),
    );

    try {
      final request = skir.CancelUserJoinRequestRequest(requestId: requestId);

      final response = await ref.mutateSkir(
        request.operation(userId: userId),
        label: "Cancel membership request",
        told: told,
      );

      switch (response) {
        case skir.CancelUserJoinRequestResponse_unknown():
          throw ApiException.unknownResponseMessage();
        case skir.CancelUserJoinRequestResponse_internalErrorWrapper():
          throw ApiException.internalServerError();
        case skir.CancelUserJoinRequestResponse_invalidRecordIdErrorWrapper(
          :final value,
        ):
          throw ApiException.invalidRecordId(value);
        case skir.CancelUserJoinRequestResponse_requestNotFoundErrorWrapper():
          throw ApiException.notFound("Join request");
        case skir.CancelUserJoinRequestResponse_successWrapper(:final value):
          _applyEvent(value.event);
          debugPrint("Join request $requestId cancelled successfully");
      }
    } catch (e) {
      state = previousState;
      ref.invalidateSelf();
      rethrow;
    }
  }

  void _applyEvent(skir.UserJoinRequestsChanged event) {
    switch (_sequenceState.apply(
      sequence: event.sequence,
      reduce: (requests) => _reduceUserJoinRequests(requests, event),
    )) {
      case SequencedEventResult.duplicate:
        return;
      case SequencedEventResult.applied:
        state = AsyncData(_sequenceState.value);
      case SequencedEventResult.gap:
        ref.invalidateSelf();
    }
  }

  /// Removes expired rows from the local projection without contacting the server.
  ///
  /// The next snapshot or change event remains authoritative if the server still
  /// reports a request.
  void cleanupExpiredRequests() {
    state = AsyncData(
      state.requireValue.where((request) => !request.isExpired).toList(),
    );
  }
}

skir.UserJoinRequestsSnapshot _userJoinRequestSnapshot(
  skir.WatchUserJoinRequestsResponse response,
) => switch (response) {
  skir.WatchUserJoinRequestsResponse_snapshotWrapper(:final value) => value,
  skir.WatchUserJoinRequestsResponse_unknown() =>
    throw ApiException.unknownResponseMessage(),
  skir.WatchUserJoinRequestsResponse_internalErrorWrapper() =>
    throw ApiException.internalServerError(),
  skir.WatchUserJoinRequestsResponse_changedWrapper() => throw StateError(
    "Snapshot request returned a delta",
  ),
};

List<skir.UserJoinRequest> _reduceUserJoinRequests(
  List<skir.UserJoinRequest> requests,
  skir.UserJoinRequestsChanged event,
) {
  return event.changes.fold(requests, (current, change) {
    return switch (change) {
      skir.UserJoinRequestsChange_unknown() =>
        throw ApiException.unknownResponseMessage(),
      skir.UserJoinRequestsChange_addWrapper(:final value) =>
        current.upsertByKey((request) => request.requestId, value),
      skir.UserJoinRequestsChange_removeWrapper(:final value) =>
        current.where((request) => request.requestId != value).toList(),
    };
  });
}
