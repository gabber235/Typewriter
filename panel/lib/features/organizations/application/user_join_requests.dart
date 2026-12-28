import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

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

  /// Asks to join the organization that [code] belongs to, see [joinCodeIn].
  ///
  /// Server rejection remains an [ApiException], including already joined,
  /// duplicate pending, expired code, and pending limit outcomes.
  Future<void> requestToJoin(String code) async {
    final userId = await ref.read(userIdProvider.future);
    if (userId == null) {
      throw ApiException.notAuthenticated();
    }

    state.ensureReady();
    final codeId = skir.recordId("organization_join_code:$code");

    final request = skir.SubmitUserJoinRequestRequest(code: codeId);

    final response = await ref.mutateSkir(
      request.operation(userId: userId),
      label: "Request membership",
    );

    switch (response) {
      case skir.SubmitUserJoinRequestResponse_unknown():
        throw ApiException.unknownResponseMessage();
      case skir.SubmitUserJoinRequestResponse_codeNotFoundErrorWrapper():
        throw const ApiException(
          code: 404,
          message: "Join code not found or expired",
        );
      case skir.SubmitUserJoinRequestResponse_internalErrorWrapper():
        throw ApiException.internalServerError();
      case skir.SubmitUserJoinRequestResponse_invalidRecordIdErrorWrapper(
        :final value,
      ):
        throw ApiException.invalidRecordId(value);
      case skir.SubmitUserJoinRequestResponse_alreadyMemberErrorWrapper():
        throw ApiException.conflict(
          "You are already a member of this organization",
        );
      case skir.SubmitUserJoinRequestResponse_noAssignableRolesErrorWrapper():
        throw ApiException.badRequest(
          "No assignable roles available for this organization",
        );
      case skir.SubmitUserJoinRequestResponse_maxPendingRequestsErrorWrapper():
        throw ApiException.badRequest("Maximum pending join requests reached");
      case skir.SubmitUserJoinRequestResponse_pendingRequestExistsErrorWrapper():
        throw ApiException.conflict(
          "You already have a pending join request for this organization",
        );
      case skir.SubmitUserJoinRequestResponse_requestMadeWrapper(:final value):
        _applyEvent(value.event);
      case skir.SubmitUserJoinRequestResponse_autoAcceptedWrapper():
        debugPrint("User was auto-accepted as a member");
    }
  }

  /// Cancels one pending request with an optimistic local removal.
  ///
  /// The prior projection is restored when the mutation fails, then the stream is
  /// invalidated to reconcile any concurrent server decision.
  Future<void> cancelRequest(skir.RecordId requestId) async {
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
