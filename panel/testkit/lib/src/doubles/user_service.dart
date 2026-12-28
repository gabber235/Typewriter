import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/doubles/nats.dart";

/// The service that knows where one user belongs, answering the panel over
/// NATS: their organizations and the requests to join they wait on.
///
/// The panel's real projections and commands run. The service keeps what the
/// panel creates, asks and takes back, and [answer] is the administrator on the
/// other side. It holds no rules: every command succeeds, unless
/// [commandFailure] says what it fails with.
final class FakeUserService {
  FakeUserService({
    List<skir.Organization> organizations = const [],
    List<skir.UserJoinRequest> joinRequests = const [],
    this.invited,
    this.commandFailure,
  }) : _organizations = [...organizations],
       _requests = [...joinRequests];

  final List<skir.Organization> _organizations;
  final List<skir.UserJoinRequest> _requests;

  /// The organization an invite belongs to, by its code. Without it every code
  /// is one nobody knows.
  final skir.Organization Function(String code)? invited;

  /// What every command fails with, or null to confirm them.
  Object? commandFailure;

  /// How long the service takes to answer a command.
  Duration latency = Duration.zero;

  var _organizationSequence = 1;
  var _requestSequence = 1;
  late FakeNats _nats;
  late String _user;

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
        (_) => organizations.responseSerializer.toBytes(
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
    final organization = skir.Organization(
      organizationId: request.organizationId,
      name: request.organizationName,
      logoUrl: request.organizationLogoUrl,
    );
    _organizations.add(organization);
    _nats.connection.emitMessageOnSubject(
      "cloud.from.user.${_user.transportIdentity}.organizations.changed",
      skir.UserOrganizationsChanged.serializer.toBytes(
        _organizationsChanged(organization),
      ),
    );
  }

  skir.CreateOrganizationResponse _create(
    skir.CreateOrganizationRequest request,
  ) {
    final organization = skir.Organization(
      organizationId: skir.recordId("organization:${request.name}"),
      name: request.name,
      logoUrl: request.logoUrl ?? "",
    );
    _organizations.add(organization);
    return skir.CreateOrganizationResponse.createSuccess(
      organization: organization,
      event: _organizationsChanged(organization),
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

  skir.UserOrganizationsChanged _organizationsChanged(
    skir.Organization added,
  ) => skir.UserOrganizationsChanged(
    sequence: ++_organizationSequence,
    changes: [skir.UserOrganizationsChange.wrapAdd(added)],
  );

  skir.UserJoinRequestsChanged _requestsChanged(
    skir.UserJoinRequestsChange change,
  ) => skir.UserJoinRequestsChanged(
    sequence: ++_requestSequence,
    changes: [change],
  );
}
