import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// How long a search may stay silent before the panel gives up on it.
///
/// The Realm stops a search that finds nothing for two minutes and says so.
/// The panel waits a little longer, so it only decides by itself when that
/// message, or the last one of a finished search, never arrived.
const realmSearchSilenceLimit = Duration(minutes: 2, seconds: 15);

/// Borrows the current connection for searches of one signed in user.
///
/// Every search gets an address of its own, so its rows reach no other tab and
/// the subscription ID of the request may repeat elsewhere.
final class NatsRealmPresentationSearchTransport {
  const NatsRealmPresentationSearchTransport({
    required this.ref,
    required this.userId,
    required this.organizationId,
    required this.realmId,
  });

  final Ref ref;
  final String userId;
  final skir.RecordId organizationId;
  final skir.RecordId realmId;

  /// Searches and gives the complete rows found so far with every update.
  ///
  /// The stream closes after the update that ends the search. A search that
  /// loses a message starts over once, and one that stays silent for
  /// [realmSearchSilenceLimit] ends as unavailable. Cancelling asks the Realm
  /// to stop, because a search there outlives the request that started it.
  Stream<skir.RealmPresentationSearchUpdate> watch(
    skir.RealmPresentationSearchRequest request,
  ) => _RealmSearchDelivery(this, request).stream;

  Stream<skir.RealmPresentationSearchStep> _steps(
    skir.RealmPresentationSearchRequest request,
    String search,
  ) => request.watch(
    ref,
    userId: userId,
    organizationId: organizationId,
    realmId: realmId,
    search: search,
    snapshot: (answer) =>
        skir.RealmPresentationSearchStep(sequence: 0, update: answer),
    reduce: (_, step) => step,
    reconciliation: const ProjectionReconciliation.latest(),
  );

  Future<void> _cancel(String search) => ref.requestSkir(
    skir.CancelRealmPresentationSearchRequest().operation(
      userId: userId,
      organizationId: organizationId,
      realmId: realmId,
      search: search,
    ),
  );
}

/// Turns the numbered steps of one search into complete snapshots.
final class _RealmSearchDelivery {
  _RealmSearchDelivery(this.transport, this.request);

  final NatsRealmPresentationSearchTransport transport;
  final skir.RealmPresentationSearchRequest request;

  late final _updates = StreamController<skir.RealmPresentationSearchUpdate>(
    onListen: _start,
    onPause: _pause,
    onResume: _resume,
    onCancel: _stop,
  );
  StreamSubscription<skir.RealmPresentationSearchStep>? _steps;
  Timer? _silence;
  var _search = "";
  var _next = 1;
  var _found = const <skir.DataValue>[];
  var _restarted = false;

  Stream<skir.RealmPresentationSearchUpdate> get stream => _updates.stream;

  void _start() {
    _search = const Uuid().v4();
    _next = 1;
    _found = const [];
    _awaitStep();
    _steps = transport
        ._steps(request, _search)
        .listen(_receive, onError: _updates.addError, onDone: _leave);
  }

  /// A paused reader keeps the steps waiting, which is no silence of the Realm.
  void _pause() {
    _silence?.cancel();
    _steps?.pause();
  }

  void _resume() {
    final steps = _steps;
    if (steps == null) return;
    _awaitStep();
    steps.resume();
  }

  void _awaitStep() {
    _silence?.cancel();
    _silence = Timer(
      realmSearchSilenceLimit,
      () => _giveUp("The search stopped answering. Try again"),
    );
  }

  void _receive(skir.RealmPresentationSearchStep step) {
    if (step.sequence == 0) {
      // The answer to the request, which a reconnect asks again. It shows no
      // progress, so a connection that keeps failing still runs into silence.
      _next = 1;
      _found = const [];
    } else if (step.sequence == _next) {
      _next++;
      _awaitStep();
    } else {
      return _recoverLostStep();
    }
    final update = step.update;
    if (update is! skir.RealmPresentationSearchUpdate_snapshotWrapper) {
      return _end(update);
    }
    final value = update.value;
    _found = List.unmodifiable([..._found, ...value.values]);
    final snapshot = skir.RealmPresentationSearchUpdate.createSnapshot(
      subscriptionId: value.subscriptionId,
      status: value.status,
      values: _found,
      guidance: value.guidance,
      diagnostics: value.diagnostics,
    );
    if (value.status == skir.RealmPresentationSearchStatus.loading) {
      _updates.add(snapshot);
    } else {
      _end(snapshot);
    }
  }

  void _recoverLostStep() {
    if (_restarted) {
      return _giveUp("The search kept losing results. Try again");
    }
    _restarted = true;
    _retire().ignore();
    _start();
  }

  /// Ends a search the Realm may still be running.
  void _giveUp(String message) {
    _retire().ignore();
    _updates.add(
      skir.RealmPresentationSearchUpdate.createUnavailableError(
        subscriptionId: request.subscriptionId,
        diagnostics: [
          skir.Diagnostic(
            id: skir.DiagnosticId(value: "panel:search:delivery"),
            origin: skir.RuleOrigin.defaultInstance,
            code: "search.delivery",
            message: message,
            severity: skir.DiagnosticSeverity.error,
            primary: null,
            related: const [],
          ),
        ],
      ),
    );
    _close();
  }

  /// Ends with the [last] update of a search that is over in the Realm.
  void _end(skir.RealmPresentationSearchUpdate last) {
    _release().ignore();
    _updates.add(last);
    _close();
  }

  /// Ends when the connection gave up on the steps, after its own error.
  void _leave() {
    _retire().ignore();
    _close();
  }

  void _close() {
    _silence?.cancel();
    unawaited(_updates.close());
  }

  /// Runs when the reader leaves. Nothing is left to stop after an ending.
  Future<void> _stop() async {
    if (_updates.isClosed) return;
    await _retire();
  }

  /// Stops listening and asks the Realm to stop, without waiting for either
  /// before starting the other.
  Future<void> _retire() {
    final search = _search;
    return Future.wait([_release(), transport._cancel(search)]);
  }

  Future<void> _release() {
    _silence?.cancel();
    final steps = _steps;
    _steps = null;
    return steps?.cancel() ?? Future.value();
  }
}
