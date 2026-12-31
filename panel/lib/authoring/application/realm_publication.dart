import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_publication.g.dart";

/// Its watch binds to the current connection, so a replaced connection
/// rebuilds the repository and observers rebind to the new one.
@Riverpod(keepAlive: true)
RealmPublicationRepository realmPublicationRepository(
  Ref ref,
  skir.RecordId organizationId,
  skir.RecordId realmId,
) => NatsRealmPublicationRepository(
  ref: ref,
  organizationId: organizationId,
  realmId: realmId,
);

/// Owns publication observation and reviewed candidate commands across popup lifetimes.
///
/// The application local work owner retains this driver while needed. Repository
/// observations replace review state, while submission activity independently
/// distinguishes sending and uncertain outcomes. A command is usable only for the
/// exact ready view it captured; disposal retires listeners without deciding the
/// outcome of an already owned submission. A replaced repository is observed
/// through [rebind], since the previous one stops hinting with its connection.
final class PublicationWorkDriver extends ChangeNotifier implements WorkDriver {
  PublicationWorkDriver(
    this.scope,
    RealmPublicationRepository repository,
    this.work, {
    this.onDispose,
  }) : _repository = repository;
  final AuthoringScope scope;
  final LocalWorkCommands work;

  /// Releases what the registration holds for this driver.
  final VoidCallback? onDispose;
  RealmPublicationRepository _repository;
  RealmPublicationRepository get repository => _repository;
  PublicationObservation _observation = PublicationObservation.fetching(
    skir.PublicationViewId(value: "initial"),
  );
  skir.PublicationView? _last;
  String? _awaitingView;

  /// Whether the last publish was refused because its review was replaced, and
  /// nothing went out since.
  bool _replaced = false;
  StreamSubscription<PublicationObservation>? _subscription;
  StreamSubscription<LocalWorkState>? _workObservation;
  bool _closed = false;
  @override
  WorkDriverId get id => WorkDriverId(domain: "publication", scope: scope);
  WorkEntryId get entry => WorkEntryId(driver: id, identity: "publication");

  void start() {
    if (_subscription != null || _closed) {
      throw StateError("Publication observation is already owned");
    }
    _workObservation = work.changes.listen((_) {
      if (!_closed) notifyListeners();
    });
    _observe();
  }

  /// Observes [next] instead of the current repository, keeping the last
  /// review on display while the new one is fetched.
  void rebind(RealmPublicationRepository next) {
    if (_closed || identical(next, _repository)) return;
    _repository = next;
    unawaited(_subscription?.cancel());
    _observation = PublicationObservation.fetching(
      _last?.id ?? skir.PublicationViewId(value: "initial"),
    );
    _observe();
    notifyListeners();
  }

  void _observe() {
    _subscription = repository.watch().listen(
      (observation) {
        if (_closed) return;
        _observation = observation;
        if (observation case AvailablePublicationObservation(:final view)) {
          _last = view;
          if (view.id.value != _awaitingView) _awaitingView = null;
          if (view.status is! skir.PublicationStatus_readyWrapper &&
              view.status is! skir.PublicationStatus_checkingWrapper) {
            _replaced = false;
          }
        }
        notifyListeners();
      },
      onError: (Object error) {
        if (_closed) return;
        _observation = PublicationObservation.unavailable(error.toString());
        notifyListeners();
      },
    );
  }

  Iterable<MutationSubmission<Object?>> get _requests =>
      work.submissions.where((submission) => submission.resources.contains(id));
  RealmPublicationView get view {
    final display = _last?.status;
    final uncertain = _requests
        .where((request) => request.result is SubmissionUncertain)
        .firstOrNull;
    if (uncertain != null) {
      return RealmPublicationView.uncertain(
        "Look in the game whether your changes are there before you try again.",
        display: display,
      );
    }
    if (_requests.any((request) => request.sending || request.result == null) ||
        _awaitingView != null) {
      return RealmPublicationView.requestActive(display: display);
    }
    if (_observation case UnavailablePublicationObservation(:final message)) {
      return RealmPublicationView.unavailable(message, display: display);
    }
    if (_observation is FetchingPublicationObservation) {
      return RealmPublicationView.checking(display: display);
    }
    final observed = (_observation as AvailablePublicationObservation).view;
    if (observed.id.value.isEmpty || !validPublicationStatus(observed.status)) {
      return RealmPublicationView.unavailable(
        "The publication view has no identity",
        display: display,
      );
    }
    return switch (observed.status) {
      skir.PublicationStatus_emptyWrapper(:final value) =>
        RealmPublicationView.empty(value),
      skir.PublicationStatus_currentWrapper(:final value)
          when value.selected.value.isNotEmpty =>
        RealmPublicationView.current(value),
      skir.PublicationStatus_readyWrapper(:final value)
          when value.candidate.value.isNotEmpty &&
              value.changes.first is! skir.PublicationChange_unknown =>
        RealmPublicationView.ready(
          value,
          RealmPublishCommand(
            value.candidate,
            () => _publish(value.candidate, observed.id),
          ),
          replaced: _replaced,
        ),
      skir.PublicationStatus_blockedWrapper(:final value) =>
        RealmPublicationView.blocked(value),
      skir.PublicationStatus_checkingWrapper() => RealmPublicationView.checking(
        display: observed.status,
      ),
      skir.PublicationStatus_publishingWrapper(:final value) =>
        RealmPublicationView.publishing(value),
      skir.PublicationStatus_unavailableWrapper(:final value) =>
        RealmPublicationView.unavailable(
          value.failure.toString(),
          display: observed.status,
        ),
      _ => RealmPublicationView.unavailable(
        "The publication review could not be interpreted",
        display: display,
      ),
    };
  }

  Future<skir.PublishAuthoringResponse> _publish(
    skir.PublicationCandidateId candidate,
    skir.PublicationViewId reviewed,
  ) async {
    if (_closed) throw StateError("Publication work is closed");
    final now = view;
    if (now is! ReadyRealmPublication || _last?.id != reviewed) {
      if (now is ReadyRealmPublication || now is CheckingRealmPublication) {
        _replaced = true;
        notifyListeners();
      }
      return skir.PublishAuthoringResponse.wrapCandidateChangedError(
        skir.PublicationViewChanged(current: _last?.id ?? reviewed),
      );
    }
    _replaced = false;
    _awaitingView = reviewed.value;
    notifyListeners();
    try {
      final commit = repository.preparePublish(candidate);
      final response = await work.execute(commit);
      // Everything is saved, so this is no work a person still has to save.
      if (response
          is skir.PublishAuthoringResponse_candidateChangedErrorWrapper) {
        _replaced = true;
        work.dismiss(commit.id);
      }
      return switch (response) {
        skir.PublishAuthoringResponse_internalErrorWrapper() ||
        skir.PublishAuthoringResponse_unknown() =>
          throw ApiException.internalServerError(),
        _ => response,
      };
    } finally {
      unawaited(_subscription?.cancel());
      if (!_closed) {
        _observation = PublicationObservation.fetching(_last?.id ?? reviewed);
        _awaitingView = null;
        _observe();
        notifyListeners();
      }
    }
  }

  @override
  WorkDriverSnapshot get snapshot =>
      publicationWorkSnapshot(entryId: entry, view: view);
  @override
  Future<void> save(WorkEntryId entry) =>
      Future.error(StateError("Publication has no draft to save"));
  @override
  bool discard(WorkEntryId entry) => false;
  @override
  Future<void> retry(WorkEntryId entry) => Future.error(
    StateError("Review current saved content before publishing"),
  );
  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    unawaited(_subscription?.cancel());
    unawaited(_workObservation?.cancel());
    onDispose?.call();
    super.dispose();
  }
}

WorkDriverSnapshot publicationWorkSnapshot({
  required WorkEntryId entryId,
  required RealmPublicationView view,
}) {
  final active =
      view is CheckingRealmPublication ||
      view is PublishingRealmPublication ||
      view is RequestActiveRealmPublication;
  final attention =
      view is BlockedRealmPublication ||
      view is UnavailableRealmPublication ||
      view is UncertainRealmPublication;
  final phase = switch (view) {
    EmptyRealmPublication() => "No saved content to publish",
    CurrentRealmPublication() => "Everything is published",
    ReadyRealmPublication() => "Saved changes ready",
    BlockedRealmPublication() => "Publish blocked",
    CheckingRealmPublication() => "Checking saved content",
    PublishingRealmPublication() => "Publishing saved content",
    RequestActiveRealmPublication() => "Awaiting publication status",
    UnavailableRealmPublication() => "Publication review unavailable",
    UncertainRealmPublication() => "Publication outcome unknown",
  };
  return WorkDriverSnapshot(
    entries: [
      WorkEntryState(
        id: entryId,
        label: "Publish saved content",
        phase: phase,
        hasWork: active || attention,
        saving: active,
        needsAttention: attention,
      ),
    ],
  );
}

extension PublicationWorkRegistration on LocalWork {
  PublicationWorkDriver getOrRegisterPublication(AuthoringScope scope) =>
      getOrRegisterScoped(WorkDriverId(domain: "publication", scope: scope), (
        ref,
      ) {
        PublicationWorkDriver? driver;
        final repository = ref.listen(
          realmPublicationRepositoryProvider(
            scope.organizationId,
            scope.realmId,
          ),
          (_, next) => driver?.rebind(next),
        );
        final created = driver = PublicationWorkDriver(
          scope,
          repository.read(),
          this,
          onDispose: repository.close,
        )..start();
        // A connection replaced while the driver started is observed too.
        return created..rebind(repository.read());
      }, destination: (ref) => RealmWorkDestination.of(ref, scope));
}

@riverpod
class RealmPublication extends _$RealmPublication {
  late PublicationWorkDriver _driver;
  @override
  Stream<RealmPublicationView> build(
    skir.RecordId organizationId,
    skir.RecordId realmId,
  ) {
    ref
      ..watch(localWorkScopeProvider)
      ..watch(localWorkControllerProvider);
    final work = ref.read(localWorkProvider.notifier);
    _driver = work.getOrRegisterPublication(
      AuthoringScope(organizationId: organizationId, realmId: realmId),
    );
    final lease = work.lease(_driver.id);
    ref.onDispose(lease.release);
    final driver = _driver;
    return Stream.multi((controller) {
      void changed() => controller.add(driver.view);
      driver.addListener(changed);
      changed();
      controller.onCancel = () => driver.removeListener(changed);
    });
  }
}
