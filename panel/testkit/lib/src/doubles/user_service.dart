import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/doubles/membership_service.dart";
import "package:typewriter_testkit/src/doubles/nats.dart";

/// The service that knows where one user belongs, answering the panel over
/// NATS: their organizations and the requests to join they wait on.
///
/// The panel's real projections and commands run. The service keeps what the
/// panel creates, asks and takes back, and [answer] is the administrator on the
/// other side. It holds no rules but the ones an invite meets: nobody asks
/// twice, for where they are already, or for more than they can wait for. Nor
/// does it let anyone but the founder change an organization, or use a name
/// that is taken, see [nameTaken]. Every other command succeeds, unless [commandFailure] says
/// what it fails with.
final class FakeUserService {
  FakeUserService({
    List<skir.Organization> organizations = const [],
    List<skir.UserJoinRequest> joinRequests = const [],
    this.invited,
    this.letsIn,
    this.nameTaken,
    this.membership,
    this.readFailure,
    this.commandFailure,
  }) : _organizations = [...organizations],
       _requests = [...joinRequests];

  final List<skir.Organization> _organizations;
  final List<skir.UserJoinRequest> _requests;

  /// The organization an invite belongs to, by its code, or null for one that
  /// nobody knows. Without it that is every code.
  final skir.Organization? Function(String code)? invited;

  /// Whether an invite lets a person in at once, by its code. Without it all of
  /// them ask first.
  final bool Function(String code)? letsIn;

  /// Whether another organization has a name. Without it every name is free.
  final bool Function(String name)? nameTaken;

  /// Who is in the open organization. A hand over changes the roles there.
  final FakeMembershipService? membership;

  /// What reading where the user belongs fails with, or null to answer.
  final Object? readFailure;

  /// What every command fails with, or null to confirm them.
  Object? commandFailure;

  /// How long the service takes to answer a command.
  Duration latency = Duration.zero;

  var _organizationSequence = 1;
  var _requestSequence = 1;
  late FakeNats _nats;
  late String _user;

  /// Where the user belongs now.
  List<skir.Organization> get organizations =>
      List.unmodifiable(_organizations);

  /// The requests that wait for an answer, oldest first.
  List<skir.UserJoinRequest> get waiting => List.unmodifiable(_requests);

  /// Answers the requests [user] makes on [nats].
  void serve(FakeNats nats, {required String user}) {
    _nats = nats;
    _user = user;
    final organizations = skir.WatchUserOrganizationsRequest().operation(
      userId: user,
    );
    final requests = skir.WatchUserJoinRequestsRequest().operation(
      userId: user,
    );
    nats
      ..registerHandler(
        organizations.subject,
        (_) => readFailure != null
            ? throw readFailure!
            : organizations.responseSerializer.toBytes(
                skir.WatchUserOrganizationsResponse.createSnapshot(
                  sequence: _organizationSequence,
                  values: _organizations,
                ),
              ),
      )
      ..registerHandler(
        requests.subject,
        (_) => requests.responseSerializer.toBytes(
          skir.WatchUserJoinRequestsResponse.createSnapshot(
            sequence: _requestSequence,
            values: _requests,
          ),
        ),
      );
    nats.commands(latency: latency, failure: () => commandFailure)
      ..call(
        skir.CreateOrganizationRequest.defaultInstance.operation(userId: user),
        skir.CreateOrganizationRequest.serializer,
        _create,
      )
      ..call(
        skir.SubmitUserJoinRequestRequest.defaultInstance.operation(
          userId: user,
        ),
        skir.SubmitUserJoinRequestRequest.serializer,
        _ask,
      )
      ..call(
        skir.CancelUserJoinRequestRequest.defaultInstance.operation(
          userId: user,
        ),
        skir.CancelUserJoinRequestRequest.serializer,
        _takeBack,
      );
    for (final organization in _organizations) {
      _serveFounder(organization.organizationId);
    }
  }

  void _serveFounder(skir.RecordId id) =>
      _nats.commands(latency: latency, failure: () => commandFailure)
        ..call(
          skir.UpdateOrganizationRequest.defaultInstance.operation(
            userId: _user,
            organizationId: id,
          ),
          skir.UpdateOrganizationRequest.serializer,
          (request) => _update(id, request),
        )
        ..call(
          skir.TransferOrganizationRequest.defaultInstance.operation(
            userId: _user,
            organizationId: id,
          ),
          skir.TransferOrganizationRequest.serializer,
          (request) => _transfer(id, request),
        )
        ..call(
          skir.DeleteOrganizationRequest.defaultInstance.operation(
            userId: _user,
            organizationId: id,
          ),
          skir.DeleteOrganizationRequest.serializer,
          (_) => _delete(id),
        );

  /// The organization with [id] if the user is its founder.
  skir.Organization? _founded(skir.RecordId id) =>
      _organizations.firstWhereOrNull(
        (it) => it.organizationId == id && it.isFoundedBy(_user),
      );

  /// Somebody else changes an organization, and everybody hears it.
  void become(skir.Organization organization) => _tell(_replace(organization));

  skir.UserOrganizationsChanged _replace(skir.Organization organization) {
    final index = _organizations.indexWhere(
      (it) => it.organizationId == organization.organizationId,
    );
    _organizations[index] = organization;
    return _changed(skir.UserOrganizationsChange.wrapUpdate(organization));
  }

  skir.UpdateOrganizationResponse _update(
    skir.RecordId id,
    skir.UpdateOrganizationRequest request,
  ) {
    final organization = _founded(id);
    if (organization == null) {
      return skir.UpdateOrganizationResponse.createNotFounderError();
    }
    if (nameTaken?.call(request.name) ?? false) {
      return skir.UpdateOrganizationResponse.createNameTakenError();
    }
    if (organization.revision != request.expectedRevision) {
      return skir.UpdateOrganizationResponse.createConflictError(
        expectedRevision: request.expectedRevision,
        actual: organization,
      );
    }
    final changed = skir.Organization(
      organizationId: id,
      name: request.name,
      logoUrl: request.logoUrl ?? "",
      founderId: organization.founderId,
      createdAt: organization.createdAt,
      revision: organization.revision + 1,
    );
    return skir.UpdateOrganizationResponse.createSuccess(
      organization: changed,
      event: _replace(changed),
    );
  }

  skir.TransferOrganizationResponse _transfer(
    skir.RecordId id,
    skir.TransferOrganizationRequest request,
  ) {
    final organization = _founded(id);
    if (organization == null) {
      return skir.TransferOrganizationResponse.createNotFounderError();
    }
    if (membership case final membership?
        when !membership.members.any((it) => it.userId == request.userId)) {
      return skir.TransferOrganizationResponse.createUserNotMemberError(
        userId: request.userId,
      );
    }
    final changed = organization.foundedBy(request.userId);
    return skir.TransferOrganizationResponse.createSuccess(
      organization: changed,
      event: _replace(changed),
      membersEvent:
          membership?.handOver(
            from: organization.founderId,
            to: request.userId,
          ) ??
          skir.OrganizationMembersChanged.defaultInstance,
    );
  }

  /// Everybody hears it before the command is answered, as on the server.
  skir.DeleteOrganizationResponse _delete(skir.RecordId id) {
    if (_founded(id) == null) {
      return skir.DeleteOrganizationResponse.createNotFounderError();
    }
    _organizations.removeWhere((it) => it.organizationId == id);
    final event = _changed(skir.UserOrganizationsChange.wrapRemove(id));
    _tell(event);
    return skir.DeleteOrganizationResponse.createSuccess(event: event);
  }

  /// Somebody answers [request] with a yes when it is [accepted]. The request
  /// goes a moment before the organization comes, as two streams tell it.
  void answer(skir.UserJoinRequest request, {required bool accepted}) {
    if (!_requests.remove(request)) return;
    _nats.connection.emitMessageOnSubject(
      "cloud.from.user.${_user.transportIdentity}.join_requests.changed",
      skir.UserJoinRequestsChanged.serializer.toBytes(
        _requestsChanged(
          skir.UserJoinRequestsChange.wrapRemove(request.requestId),
        ),
      ),
    );
    if (!accepted) return;
    _letIn(
      organizationToShow(
        organizationId: request.organizationId,
        name: request.organizationName,
        logoUrl: request.organizationLogoUrl,
      ),
    );
  }

  /// Puts the user somewhere else: in [organizations] and waiting on
  /// [joinRequests], and nowhere besides. A running panel hears it.
  void move({
    required List<skir.Organization> organizations,
    List<skir.UserJoinRequest> joinRequests = const [],
  }) {
    final organizationChanges = skir.UserOrganizationsChanged(
      sequence: ++_organizationSequence,
      changes: [
        for (final old in _organizations)
          skir.UserOrganizationsChange.wrapRemove(old.organizationId),
        for (final organization in organizations)
          skir.UserOrganizationsChange.wrapAdd(organization),
      ],
    );
    final requestChanges = skir.UserJoinRequestsChanged(
      sequence: ++_requestSequence,
      changes: [
        for (final old in _requests)
          skir.UserJoinRequestsChange.wrapRemove(old.requestId),
        for (final request in joinRequests)
          skir.UserJoinRequestsChange.wrapAdd(request),
      ],
    );
    _organizations
      ..clear()
      ..addAll(organizations);
    _requests
      ..clear()
      ..addAll(joinRequests);
    _nats.connection
      ..emitMessageOnSubject(
        "cloud.from.user.${_user.transportIdentity}.organizations.changed",
        skir.UserOrganizationsChanged.serializer.toBytes(organizationChanges),
      )
      ..emitMessageOnSubject(
        "cloud.from.user.${_user.transportIdentity}.join_requests.changed",
        skir.UserJoinRequestsChanged.serializer.toBytes(requestChanges),
      );
  }

  skir.UserOrganizationsChanged _letIn(skir.Organization organization) {
    _organizations.add(organization);
    final event = _changed(skir.UserOrganizationsChange.wrapAdd(organization));
    _tell(event);
    return event;
  }

  void _tell(skir.UserOrganizationsChanged event) =>
      _nats.connection.emitMessageOnSubject(
        "cloud.from.user.${_user.transportIdentity}.organizations.changed",
        skir.UserOrganizationsChanged.serializer.toBytes(event),
      );

  skir.CreateOrganizationResponse _create(
    skir.CreateOrganizationRequest request,
  ) {
    final organization = skir.Organization(
      organizationId: skir.recordId("organization:${request.name}"),
      name: request.name,
      logoUrl: request.logoUrl ?? "",
      founderId: skir.recordId("user:$_user"),
      createdAt: clock.now(),
      revision: 1,
    );
    _organizations.add(organization);
    _serveFounder(organization.organizationId);
    return skir.CreateOrganizationResponse.createSuccess(
      organization: organization,
      event: _changed(skir.UserOrganizationsChange.wrapAdd(organization)),
    );
  }

  skir.SubmitUserJoinRequestResponse _ask(
    skir.SubmitUserJoinRequestRequest request,
  ) {
    final organization = invited?.call(request.code.id);
    if (organization == null) {
      return skir.SubmitUserJoinRequestResponse.createCodeNotFoundError(
        code: request.code,
      );
    }
    final id = organization.organizationId;
    if (_organizations.any((it) => it.organizationId == id)) {
      return skir.SubmitUserJoinRequestResponse.createAlreadyMemberError();
    }
    if (_requests.any((it) => it.organizationId == id)) {
      return skir
          .SubmitUserJoinRequestResponse.createPendingRequestExistsError();
    }
    if (letsIn?.call(request.code.id) ?? false) {
      return skir.SubmitUserJoinRequestResponse.createAutoAccepted(
        member: skir.AutoAcceptedMember(
          organizationId: id,
          organizationName: organization.name,
          organizationLogoUrl: organization.logoUrl,
          roles: const [],
        ),
        event: _letIn(organization),
      );
    }
    if (_requests.length >= UserJoinRequests.mostPending) {
      return skir.SubmitUserJoinRequestResponse.createMaxPendingRequestsError();
    }
    final made = skir.UserJoinRequest(
      requestId: skir.recordId("request_to_join:${organization.name}"),
      organizationId: organization.organizationId,
      organizationName: organization.name,
      organizationLogoUrl: organization.logoUrl,
      requestedAt: clock.now(),
      expiresAt: clock.now().add(const Duration(days: 7)),
    );
    _requests.add(made);
    return skir.SubmitUserJoinRequestResponse.createRequestMade(
      request: made,
      event: _requestsChanged(skir.UserJoinRequestsChange.wrapAdd(made)),
    );
  }

  skir.CancelUserJoinRequestResponse _takeBack(
    skir.CancelUserJoinRequestRequest request,
  ) {
    _requests.removeWhere((it) => it.requestId == request.requestId);
    return skir.CancelUserJoinRequestResponse.createSuccess(
      event: _requestsChanged(
        skir.UserJoinRequestsChange.wrapRemove(request.requestId),
      ),
    );
  }

  skir.UserOrganizationsChanged _changed(skir.UserOrganizationsChange change) =>
      skir.UserOrganizationsChanged(
        sequence: ++_organizationSequence,
        changes: [change],
      );

  skir.UserJoinRequestsChanged _requestsChanged(
    skir.UserJoinRequestsChange change,
  ) => skir.UserJoinRequestsChanged(
    sequence: ++_requestSequence,
    changes: [change],
  );
}

extension ChangedFounder on skir.Organization {
  /// The same organization after somebody handed it to [user].
  skir.Organization foundedBy(skir.RecordId user) => skir.Organization(
    organizationId: this.organizationId,
    name: name,
    logoUrl: logoUrl,
    founderId: user,
    createdAt: createdAt,
    revision: revision + 1,
  );
}
