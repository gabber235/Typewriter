part of "members.dart";

/// The membership command owner for one organization in the current resource
/// session. Repeated reads share the repository and its mutation boundary.
@Riverpod(keepAlive: true)
MembershipResourceRepository membershipResourceRepository(
  Ref ref,
  skir.RecordId organization,
) {
  final repository = MembershipResourceRepository(
    ref.watch(resourceSessionProvider),
    organization,
  );
  ref.onDispose(repository.dispose);
  return repository;
}

/// Owns membership command preparation and confirmed projection facts.
///
/// Each method freezes a request for the local work controller to submit later.
/// Accepted replies publish their captured events through the same sequenced
/// projections as broker delivery. These streams do not replay earlier events.
/// Repository lifetime follows [ResourceSession], while [organization]
/// fixes the scope for every prepared command.
final class MembershipResourceRepository {
  MembershipResourceRepository(this.session, this.organization);

  final ResourceSession session;
  final skir.RecordId organization;
  final _members = StreamController<skir.OrganizationMembersChanged>.broadcast(
    sync: true,
  );
  final _requests =
      StreamController<skir.OrganizationJoinRequestsChanged>.broadcast(
        sync: true,
      );
  final _codes = StreamController<skir.OrganizationJoinCodesChanged>.broadcast(
    sync: true,
  );
  final _removals = <Object, (MembershipRemovalKind, skir.RecordId)>{};
  var _disposed = false;

  Stream<skir.OrganizationMembersChanged> get members => _members.stream;
  Stream<skir.OrganizationJoinRequestsChanged> get requests => _requests.stream;
  Stream<skir.OrganizationJoinCodesChanged> get codes => _codes.stream;

  (MembershipRemovalKind, skir.RecordId)? removalFor(Object submission) =>
      _removals[submission];

  void checkActive() {
    session.checkActive();
    if (_disposed) throw StateError("The membership resource session ended");
  }

  String get _userId {
    checkActive();
    return session.requireUserId();
  }

  PreparedCommit<skir.ApproveOrganizationJoinRequestsResponse> approve(
    Iterable<skir.RecordId> requestIds,
    List<skir.OrganizationRole> roles,
  ) {
    final ids = List<skir.RecordId>.unmodifiable(requestIds);
    final selectedRoles = List<skir.OrganizationRole>.unmodifiable(roles);
    final request = skir.ApproveOrganizationJoinRequestsRequest(
      requestIds: ids,
      roleIds: selectedRoles.map((role) => role.roleId),
    );
    return session.transport.prepare(
      request.operation(userId: _userId, organizationId: organization),
      label: "Let people in",
      check: "Look whether they are members by now.",
      resources: {for (final id in ids) (organization, id)},
      onResponse: (response) async {
        checkActive();
        if (response
            case skir.ApproveOrganizationJoinRequestsResponse_successWrapper(
              :final value,
            )) {
          _requests.add(value.joinRequestsEvent);
          _members.add(value.membersEvent);
        }
      },
    );
  }

  PreparedCommit<skir.DeclineOrganizationJoinRequestResponse> decline(
    skir.RecordId requestId,
  ) {
    final submissionId = uuid.v4();
    final request = skir.DeclineOrganizationJoinRequestRequest(
      requestId: requestId,
    );
    _removals[submissionId] = (MembershipRemovalKind.joinRequest, requestId);
    return session.transport.prepare(
      request.operation(userId: _userId, organizationId: organization),
      submissionId: submissionId,
      label: "Decline a request to join",
      check: "Look whether they still want to join.",
      resources: {(organization, requestId)},
      onResponse: (response) async {
        checkActive();
        if (response
            case skir.DeclineOrganizationJoinRequestResponse_successWrapper(
              :final value,
            )) {
          _requests.add(value.event);
        }
      },
    );
  }

  PreparedCommit<skir.GenerateOrganizationJoinCodeResponse> generate({
    JoinCodeOptions options = const JoinCodeOptions(),
  }) {
    final request = skir.GenerateOrganizationJoinCodeRequest(
      singleUse: options.singleUse,
      expiration: switch (options.expiration) {
        JoinCodeExpirationNever() =>
          skir.GenerateOrganizationJoinCodeRequest_Expiration.never,
        JoinCodeExpirationDuration(:final duration) =>
          skir.GenerateOrganizationJoinCodeRequest_Expiration.createDuration(
            milliseconds: duration.inMilliseconds,
          ),
      },
      autoAccept: skir.GenerateOrganizationJoinCodeRequest_AutoAccept(
        roleIds: options.autoAcceptRoleIds,
      ),
    );
    return session.transport.prepare(
      request.operation(userId: _userId, organizationId: organization),
      label: "Make an invite link",
      check: "Look for it under Invite links on the People page.",
      onResponse: (response) async {
        checkActive();
        if (response
            case skir.GenerateOrganizationJoinCodeResponse_successWrapper(
              :final value,
            )) {
          _codes.add(value.event);
        }
      },
    );
  }

  PreparedCommit<skir.RevokeOrganizationJoinCodeResponse> revoke(
    skir.RecordId codeId,
  ) {
    final submissionId = uuid.v4();
    final request = skir.RevokeOrganizationJoinCodeRequest(codeId: codeId);
    _removals[submissionId] = (MembershipRemovalKind.joinCode, codeId);
    return session.transport.prepare(
      request.operation(userId: _userId, organizationId: organization),
      submissionId: submissionId,
      label: "Revoke an invite link",
      check: "Look whether it is still under Invite links.",
      resources: {(organization, codeId)},
      onResponse: (response) async {
        checkActive();
        if (response
            case skir.RevokeOrganizationJoinCodeResponse_successWrapper(
              :final value,
            )) {
          _codes.add(value.event);
        }
      },
    );
  }

  PreparedCommit<skir.UpdateOrganizationMemberRolesResponse> updateRoles(
    Iterable<skir.RecordId> memberIds,
    List<skir.OrganizationRole> requestedRoles,
  ) {
    final ids = List<skir.RecordId>.unmodifiable(memberIds);
    final roles = List<skir.OrganizationRole>.unmodifiable(requestedRoles);
    final request = skir.UpdateOrganizationMemberRolesRequest(
      userIds: ids,
      roleIds: roles
          .where((role) => role.assignable)
          .map((role) => role.roleId),
    );
    return session.transport.prepare(
      request.operation(userId: _userId, organizationId: organization),
      label: "Change roles",
      check: "Look at their roles on the People page.",
      resources: {for (final id in ids) (organization, id)},
      onResponse: (response) async {
        checkActive();
        if (response
            case skir.UpdateOrganizationMemberRolesResponse_successWrapper(
              :final value,
            )) {
          _members.add(value.event);
        }
      },
    );
  }

  PreparedCommit<skir.RemoveOrganizationMemberResponse> remove(
    skir.RecordId memberId,
  ) {
    final request = skir.RemoveOrganizationMemberRequest(userId: memberId);
    return session.transport.prepare(
      request.operation(userId: _userId, organizationId: organization),
      label: "Remove a member",
      check: "Look whether they are still a member.",
      resources: {(organization, memberId)},
      onResponse: (response) async {
        checkActive();
        if (response case skir.RemoveOrganizationMemberResponse_successWrapper(
          :final value,
        )) {
          _members.add(value.event);
        }
      },
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _removals.clear();
    unawaited(_members.close());
    unawaited(_requests.close());
    unawaited(_codes.close());
  }
}

enum MembershipRemovalKind { joinRequest, joinCode }
