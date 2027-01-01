import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

abstract interface class RealmPublicationRepository {
  PreparedCommit<skir.PublishAuthoringResponse> preparePublish(
    skir.PublicationCandidateId candidate,
  );

  /// What the realm says about the saved content, for as long as somebody
  /// listens. It never fails: a check that does is observed as such, and is
  /// repeated until the realm gives a review. A realm that leaves the first
  /// question open until it times out still reads as fetching.
  Stream<PublicationObservation> watch();
}

/// Reconciles publication hints into complete, identity checked review views.
///
/// Each newer hint cancels the previous fetch and fences late completion. A view
/// changed response follows the new identity; stream cancellation stops the
/// fetch, the hint observation and every retry. Prepared publication requests
/// use the submission owner and declare automatic replay unsupported because
/// the original outcome may be unknown.
final class NatsRealmPublicationRepository
    implements RealmPublicationRepository {
  NatsRealmPublicationRepository({
    required this.ref,
    required this.organizationId,
    required this.realmId,
  });

  final Ref ref;
  final skir.RecordId organizationId;
  final skir.RecordId realmId;

  @override
  PreparedCommit<skir.PublishAuthoringResponse> preparePublish(
    skir.PublicationCandidateId candidate,
  ) => ref.prepareSkir(
    skir.PublishAuthoringRequest(candidate: candidate)
        .operation(organizationId: organizationId, realmId: realmId),
    label: "Publish saved content",
    resources: {
      WorkDriverId(
        domain: "publication",
        scope: AuthoringScope(organizationId: organizationId, realmId: realmId),
      ),
    },
    replay: SubmissionReplay.unsupported,
  );

  @override
  Stream<PublicationObservation> watch() => Stream.multi((output) {
    final checks = _PublicationChecks(this, output)..start();
    output.onCancel = checks.stop;
  });

  Stream<skir.PublicationViewChanged> _hints() =>
      skir.WatchPublicationRequest().watch(
        ref,
        organizationId: organizationId,
        realmId: realmId,
        snapshot: (response) => switch (response) {
          skir.WatchPublicationResponse_viewChangedWrapper(:final value) =>
            value,
          _ => throw StateError("Publication review is unavailable"),
        },
        reduce: (_, event) => event,
        reconciliation: const ProjectionReconciliation.latest(),
      );

  Future<skir.PublicationView> _review(
    skir.PublicationViewId expected, {
    required Future<void> cancelled,
  }) async {
    final transport = SkirMutationClient(
      () => ref.read(natsProvider.future),
      () => ref.read(panelTelemetryProvider.future),
    );
    final operation = skir.QueryPublicationViewRequest(expected: expected)
        .operation(organizationId: organizationId, realmId: realmId);
    final response = await transport.request(
      operation.subject,
      operation.requestBytes,
      operation.responseSerializer,
      cancelled: cancelled,
    );
    final view = switch (response) {
      skir.QueryPublicationViewResponse_viewWrapper(:final value) => value,
      skir.QueryPublicationViewResponse_viewChangedErrorWrapper(:final value) =>
        throw PublicationViewChanged(value.current),
      _ => throw StateError("Publication review is unavailable"),
    };
    if (view.id != expected) {
      throw StateError("The publication review differs from its request");
    }
    return view;
  }
}

/// The checks of one listener, from its first hint until it leaves.
///
/// A failed fetch is fetched again. Failed hints are observed anew, since a
/// realm that does not respond ends them for good. Until a review arrives the
/// listener keeps seeing how the check failed, also while an attempt runs.
final class _PublicationChecks {
  _PublicationChecks(this._repository, this._output);

  final NatsRealmPublicationRepository _repository;
  final MultiStreamController<PublicationObservation> _output;
  late final _retry = RetryWait(_again, onlineAgain: networkReturns());
  StreamSubscription<skir.PublicationViewChanged>? _hints;

  /// The review to fetch, or null while no hint told of one.
  skir.PublicationViewId? _expected;
  Completer<void>? _fetching;

  /// How the last check failed, or null since a review arrived.
  PublicationObservation? _failure;

  void start() {
    _hints = _repository._hints().listen((hint) {
      _retry.succeeded();
      unawaited(_fetch(hint.current));
    }, onError: _hintsFailed);
  }

  Future<void> stop() async {
    _stopFetching();
    _retry.dispose();
    await _hints?.cancel();
  }

  void _again() {
    // A rebuilt repository has its own checks, and this one cannot ask anymore.
    if (!_repository.ref.mounted) return;
    switch (_expected) {
      case null:
        start();
      case final expected:
        unawaited(_fetch(expected));
    }
  }

  void _hintsFailed(Object error, StackTrace stackTrace) {
    _stopFetching();
    _expected = null;
    unawaited(_hints?.cancel());
    _failed(error, stackTrace);
  }

  Future<void> _fetch(skir.PublicationViewId expected) async {
    _stopFetching();
    final cancelled = _fetching = Completer<void>();
    _expected = expected;
    if (_failure == null) {
      _output.add(PublicationObservation.fetching(expected));
    }
    try {
      final view = await _repository._review(
        expected,
        cancelled: cancelled.future,
      );
      if (cancelled.isCompleted) return;
      _retry.succeeded();
      _failure = null;
      _output.add(PublicationObservation.available(view));
      if (view.status case skir.PublicationStatus_unavailableWrapper(
        :final value,
      )) {
        _report(StateError("The realm could not check: ${value.failure}"));
      }
    } on PublicationViewChanged catch (changed) {
      if (!cancelled.isCompleted) unawaited(_fetch(changed.current));
    } on Object catch (error, stackTrace) {
      if (!cancelled.isCompleted) _failed(error, stackTrace);
    }
  }

  void _failed(Object error, StackTrace stackTrace) {
    final failure = error is NatsClientException && !isAccessRefusal(error)
        ? const PublicationObservation.unanswered()
        : const PublicationObservation.unavailable();
    if (failure != _failure) {
      _failure = failure;
      _output.add(failure);
      // A failed request is already traced with its cause.
      if (error is! NatsClientException) _report(error, stackTrace);
    }
    _retry.failed();
  }

  /// Tells developers the cause, since a person only reads that it failed.
  void _report(Object error, [StackTrace? stackTrace]) =>
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: "realm publication",
          context: ErrorDescription("checking the saved content"),
        ),
      );

  void _stopFetching() {
    if (_fetching case final fetching? when !fetching.isCompleted) {
      fetching.complete();
    }
  }
}

final class PublicationViewChanged implements Exception {
  const PublicationViewChanged(this.current);
  final skir.PublicationViewId current;
}
