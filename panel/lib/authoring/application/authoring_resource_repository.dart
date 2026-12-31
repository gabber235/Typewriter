part of "authoring_session.dart";

/// Owns authoring invalidation subscriptions for one organization and Realm.
///
/// Rebinding retires old listeners and fences late callbacks by transport
/// generation. Reconnect schedules a current snapshot refresh rather than replaying
/// events. Reads and preparation borrow the session transport; commit preparation
/// hands delivery to its submission owner with identical replay under the
/// request's submission key.
final class AuthoringResourceRepository {
  AuthoringResourceRepository(this.session, this.organization, this.realm);

  final ResourceSession session;
  final skir.RecordId organization;
  final skir.RecordId realm;
  // Delivered asynchronously: a listener may rebuild its owner and so dispose
  // this repository, which must never happen inside the event's own dispatch.
  final _changes = StreamController<skir.AuthoringChanged>.broadcast();
  final _invalidations = StreamController<void>.broadcast();
  final Completer<void> _disposed = Completer<void>();

  Stream<skir.AuthoringChanged> get changes => _changes.stream;
  Stream<void> get invalidations => _invalidations.stream;

  NatsSubscription? _authoringSubscription;
  StreamSubscription<NatsMessage>? _authoringMessages;
  StreamSubscription<NatsConnectionState>? _lifecycle;
  var _started = false;
  var _isDisposed = false;
  var _reconnectNeedsRefresh = false;
  NatsClient? _boundTransport;
  var _transportGeneration = 0;
  Future<void>? _binding;

  Future<void> start() async {
    if (_started) {
      await _binding;
      return;
    }
    _started = true;
    await rebindTransport(await session.transport.client);
  }

  Future<void> rebindTransport(NatsClient client) {
    if (!_started || _isDisposed) return Future<void>.value();
    if (identical(_boundTransport, client)) {
      return _binding ?? Future<void>.value();
    }
    _boundTransport = client;
    final generation = ++_transportGeneration;
    final previous = _binding;
    final binding = () async {
      if (previous != null) {
        try {
          await previous;
        } on Object {
          // A failed binding does not own the replacement connection.
        }
      }
      if (!_acceptsTransport(generation)) return;
      await _authoringMessages?.cancel();
      await _lifecycle?.cancel();
      await _authoringSubscription?.unsubscribe();
      _authoringMessages = null;
      _lifecycle = null;
      _authoringSubscription = null;
      if (!_acceptsTransport(generation)) return;
      _lifecycle = client.connectionStateChanges.listen((value) {
        if (_acceptsTransport(generation)) _onLifecycle(value);
      });
      _onLifecycle(client.connectionState);
      final subscription = await client.subscribe(
        AuthoringChangedRouteEvent.subject(
          organizationId: organization,
          realmId: realm,
        ),
      );
      if (!_acceptsTransport(generation)) {
        await subscription.unsubscribe();
        return;
      }
      _authoringSubscription = subscription;
      _authoringMessages = subscription.messages.listen(
        (message) {
          if (_acceptsTransport(generation)) _acceptAuthoringMessage(message);
        },
        onError: (Object _, StackTrace _) {
          if (_acceptsTransport(generation)) _invalidations.add(null);
        },
      );
      _invalidations.add(null);
    }();
    _binding = binding;
    return binding;
  }

  bool _acceptsTransport(int generation) =>
      !_isDisposed && _transportGeneration == generation;

  Future<skir.AuthoringState> fetch({
    required skir.CatalogGeneration generation,
  }) async {
    session.checkActive();
    final operation = skir.QueryAuthoringStateRequest(
      generation: generation,
      scope: skir.AuthoringScope.whole,
    ).operation(organizationId: organization, realmId: realm);
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
      cancelled: _disposed.future,
    );
    session.checkActive();
    return switch (response) {
      skir.QueryAuthoringStateResponse_stateWrapper(:final value) => value,
      skir.QueryAuthoringStateResponse_catalogChangedErrorWrapper(
        :final value,
      ) =>
        throw CatalogGenerationChanged(value.actualGeneration),
      _ => throw ApiException.internalServerError(),
    };
  }

  Future<skir.ReadCollectionResponse> readCollection(
    skir.ReadCollectionRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  Future<skir.OfferTypesResponse> offerTypes(
    skir.OfferTypesRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  Future<skir.ResolveContentTypesResponse> resolveContentTypes(
    skir.ResolveContentTypesRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  Future<skir.CompleteFormulaResponse> completeFormula(
    skir.CompleteFormulaRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  Future<skir.DisplayFormulaResponse> displayFormula(
    skir.DisplayFormulaRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  Future<skir.ExplainFormulaResponse> explainFormula(
    skir.ExplainFormulaRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  Future<skir.PrepareInputFixesResponse> prepareInputFixes(
    skir.PrepareInputFixesRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  Future<skir.PreviewTypeArgumentChangeResponse> previewTypeArgumentChange(
    skir.PreviewTypeArgumentChangeRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return switch (response) {
      skir.PreviewTypeArgumentChangeResponse_internalErrorWrapper() ||
      skir.PreviewTypeArgumentChangeResponse_unknown() =>
        throw ApiException.internalServerError(),
      _ => response,
    };
  }

  /// The Realm answers a repeated [skir.CommitPreparedEditRequest.submission]
  /// with the commit it made and the current saved state, and applies nothing,
  /// so an unanswered commit may be sent again byte for byte. Once it can no
  /// longer prove whether the commit was saved, it says so instead.
  PreparedCommit<skir.CommitPreparedEditResponse> prepareCommit(
    skir.CommitPreparedEditRequest commit,
  ) => session.transport.prepare(
    commit.operation(
      userId: session.requireUserId(),
      organizationId: organization,
      realmId: realm,
    ),
    submissionId: commit.submission.key,
    replay: SubmissionReplay.identicalRequest,
    label: "Save Realm changes",
    resources: {
      for (final resource in commit.edit.editedResources)
        (organization, realm, resource),
    },
    rejectionMessage: (response) => response.rejectionMessage,
  );

  Future<skir.QueryAuthoringHistoryResponse> readHistory(
    skir.QueryAuthoringHistoryRequest request,
  ) async {
    session.checkActive();
    final operation = request.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return response;
  }

  /// Reverses one commit, which changed [resources]. A repeat is answered as
  /// one of [prepareCommit] is.
  PreparedCommit<skir.UndoAuthoringCommitResponse> prepareUndo(
    skir.UndoAuthoringCommitRequest request, {
    required Set<skir.ResourceId> resources,
  }) => session.transport.prepare(
    request.operation(
      userId: session.requireUserId(),
      organizationId: organization,
      realmId: realm,
    ),
    submissionId: request.submission.key,
    replay: SubmissionReplay.identicalRequest,
    label: "Undo a Realm change",
    resources: {
      for (final resource in resources) (organization, realm, resource),
    },
    rejectionMessage: (response) => response.rejectionMessage,
  );

  Future<skir.PrepareTypeArgumentChangeResponse> prepareTypeArgumentChange(
    skir.TypeArgumentChangePreview preview,
  ) async {
    session.checkActive();
    final operation = preview.operation(
      organizationId: organization,
      realmId: realm,
    );
    final response = await session.transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
    );
    session.checkActive();
    return switch (response) {
      skir.PrepareTypeArgumentChangeResponse_internalErrorWrapper() ||
      skir.PrepareTypeArgumentChangeResponse_unknown() =>
        throw ApiException.internalServerError(),
      _ => response,
    };
  }

  void _acceptAuthoringMessage(NatsMessage message) {
    if (_isDisposed) return;
    try {
      _changes.add(skir.AuthoringChanged.serializer.fromBytes(message.payload));
    } on Object {
      _invalidations.add(null);
    }
  }

  void _onLifecycle(NatsConnectionState lifecycle) {
    if (_isDisposed) return;
    switch (lifecycle) {
      case NatsReconnecting() || NatsFailed():
        _reconnectNeedsRefresh = true;
      case NatsConnected() when _reconnectNeedsRefresh:
        _reconnectNeedsRefresh = false;
        _invalidations.add(null);
      case NatsConnecting() || NatsConnected() || NatsClosed():
    }
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _transportGeneration++;
    _disposed.complete();
    unawaited(_authoringMessages?.cancel());
    unawaited(_lifecycle?.cancel());
    unawaited(_authoringSubscription?.unsubscribe());
    unawaited(_changes.close());
    unawaited(_invalidations.close());
  }
}

extension CommitPreparedEditResponseMessaging
    on skir.CommitPreparedEditResponse {
  String get rejectionMessage => switch (this) {
    skir.CommitPreparedEditResponse_rejectedErrorWrapper(:final value) =>
      value.rejectionMessage,
    skir.CommitPreparedEditResponse_conflictErrorWrapper() =>
      "Someone else changed this at the same moment",
    skir.CommitPreparedEditResponse_catalogChangedErrorWrapper() =>
      "The editor catalog changed",
    skir.CommitPreparedEditResponse.unknownSubmissionError =>
      "The Realm can no longer tell whether this edit was saved. Check the "
          "current value before saving again",
    skir.CommitPreparedEditResponse.forbiddenError =>
      "You may not save this edit",
    _ => "The operation was rejected",
  };
}

extension ValueProblemMessages on Iterable<skir.ValueProblem> {
  String get rejectionMessage {
    final values = toList(growable: false);
    if (values.isEmpty) return "The Realm rejected this edit";
    const shownLimit = 5;
    final shown = values
        .take(shownLimit)
        .map((problem) => problem.locatedMessage)
        .join("; ");
    final remaining = values.length - shownLimit;
    return remaining > 0
        ? "The Realm rejected this edit: $shown; and $remaining more"
        : "The Realm rejected this edit: $shown";
  }
}

extension ValueProblemMessaging on skir.ValueProblem {
  String get locatedMessage {
    final path = location.path.segments
        .map(
          (segment) => switch (segment) {
            skir.PathSegment_fieldWrapper(:final value) => value.name,
            skir.PathSegment_itemWrapper(:final value) => value.id.value,
            skir.PathSegment.mapKey => "key",
            skir.PathSegment.mapValue => "value",
            _ => "unknown",
          },
        )
        .join(".");
    final locationLabel = path.isEmpty
        ? location.resource.value
        : "${location.resource.value}:$path";
    return "$code at $locationLabel";
  }
}

extension PreparedEditResources on skir.PreparedEdit {
  Iterable<skir.ResourceId> get editedResources sync* {
    for (final intent in intents) {
      switch (intent) {
        case skir.EditIntent_createResourceWrapper(:final value):
          yield value.id;
        case skir.EditIntent_deleteResourceWrapper(:final value):
          yield value.id;
        case skir.EditIntent_unsetFieldWrapper(:final value):
          yield value.resource;
        case skir.EditIntent_setValueWrapper(:final value):
          yield value.at.resource;
        case skir.EditIntent_insertWrapper(:final value):
          yield value.at.resource;
        case skir.EditIntent_removeWrapper(:final value):
          yield value.at.resource;
        case skir.EditIntent_moveWrapper(:final value):
          yield value.at.resource;
        case skir.EditIntent_connectRelationWrapper(:final value):
          yield value.source.source;
          yield value.target;
        case skir.EditIntent_disconnectRelationWrapper(:final value):
          yield value.location.resource;
        case skir.EditIntent_retagWrapper(:final value):
          yield value.at.resource;
        case skir.EditIntent_configureResourceWrapper(:final value):
          yield value.resource;
        case skir.EditIntent_setTypesWrapper(:final value):
          yield value.resource;
        case skir.EditIntent_unknown():
      }
    }
  }
}
