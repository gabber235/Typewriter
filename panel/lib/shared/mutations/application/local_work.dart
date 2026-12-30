import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "local_work.freezed.dart";
part "local_work.g.dart";

/// Scope that determines which authenticated workspace owns local work.
///
/// A change to either value replaces the private [ScopedWorkSession]. Work is
/// therefore never carried across users or organizations accidentally.
@freezed
abstract class LocalWorkScope with _$LocalWorkScope {
  const factory LocalWorkScope({
    required String? userId,
    required skir.RecordId? organizationId,
  }) = _LocalWorkScope;
}

/// Optional organization and realm scope used to distinguish editor resources.
///
/// The scope is part of an [EditorResourceKey], so equal identities in
/// different resource domains do not share draft or submission state.
@freezed
abstract class EditorResourceScope with _$EditorResourceScope {
  const factory EditorResourceScope({
    required skir.RecordId organizationId,
    skir.RecordId? realmId,
  }) = _EditorResourceScope;
}

/// Stable identity of a resource inside the local work session.
///
/// [identity] identifies the resource and [scope] prevents collisions between
/// domains that use the same identity shape. The key is also the lease and
/// mutation reservation boundary.
@freezed
abstract class EditorResourceKey with _$EditorResourceKey {
  const factory EditorResourceKey({
    required Object? scope,
    required Object identity,
  }) = _EditorResourceKey;
}

/// A live navigation destination owned by one local work session.
///
/// The destination reports whether the resource is currently visible and
/// opens that exact resource when requested. The resource owner disposes it
/// when its lease and draft work both end.
abstract class WorkDestination extends ChangeNotifier {
  /// Whether this destination currently displays its resource.
  bool get isCurrent;

  /// Navigates to the resource represented by this destination.
  Future<void> open();
}

@Riverpod(keepAlive: true)
LocalWorkScope localWorkScope(Ref ref) => LocalWorkScope(
  userId: ref.watch(userIdProvider.select((value) => value.value)),
  organizationId: ref.watch(organizationIdProvider),
);

/// Stable command owner that privately replaces work when its scope changes.
///
/// Riverpod keeps this command surface stable for callers. Mutable resources,
/// reservations, submissions, and editor lifetimes belong to the current
/// [ScopedWorkSession], which is discarded when [localWorkScope] changes.
@Riverpod(keepAlive: true)
class LocalWork extends _$LocalWork implements LocalWorkCommands {
  LocalWorkScope? _scope;
  ScopedWorkSession? _session;
  StreamSubscription<LocalWorkState>? _subscription;

  ScopedWorkSession get _activeSession => _session!;

  @override
  LocalWorkState build() {
    final scope = ref.watch(localWorkScopeProvider);
    if (_session == null || _scope != scope) _replace(scope);
    // Riverpod runs dispose callbacks before every rebuild and then forgets
    // them, so each build registers the release of the session it keeps.
    ref.onDispose(_dispose);
    return _activeSession.state;
  }

  void _replace(LocalWorkScope scope) {
    unawaited(_subscription?.cancel());
    _session?.dispose();
    final session = ScopedWorkSession();
    _scope = scope;
    _session = session;
    _subscription = session.changes.listen((next) {
      if (ref.mounted && identical(_session, session)) state = next;
    });
  }

  void _dispose() {
    unawaited(_subscription?.cancel());
    _session?.dispose();
    _subscription = null;
    _session = null;
    _scope = null;
  }

  @override
  Stream<LocalWorkState> get changes => _activeSession.changes;

  @override
  List<MutationSubmission<Object?>> get submissions =>
      _activeSession.submissions;

  @override
  Future<MutationReservation> reserve(Set<Object> resources) =>
      _activeSession.reserve(resources);

  @override
  MutationSubmission<T> start<T>(
    PreparedCommit<T> commit, {
    MutationReservation? reservation,
    EditorDelayScheduler? redelivery,
  }) => _activeSession.start(
    commit,
    reservation: reservation,
    redelivery: redelivery,
  );

  @override
  Future<T> execute<T>(PreparedCommit<T> commit, {ToldFailures? told}) =>
      _activeSession.execute(commit, told: told);

  @override
  void track<T>(MutationSubmission<T> submission) =>
      _activeSession.track(submission);

  @override
  void dismiss(Object id) => _activeSession.dismiss(id);

  @override
  void setDestination(WorkDriverId driver, WorkDestination? destination) =>
      _activeSession.setDestination(driver, destination);

  @override
  WorkReviewLease? review(WorkEntryId entry) => _activeSession.review(entry);

  @override
  Future<void> retrySubmission(Object id) => _activeSession.retrySubmission(id);

  @override
  Future<void> retry(WorkEntryId entry) => _activeSession.retry(entry);

  @override
  Future<void> save(WorkEntryId entry) => _activeSession.save(entry);

  @override
  WorkDriverId register(WorkDriver driver, {WorkDestination? destination}) =>
      _activeSession.register(driver, destination: destination);

  @override
  D getOrRegister<D extends WorkDriver>(
    WorkDriverId id,
    D Function() create, {
    WorkDestination? destination,
  }) => _activeSession.getOrRegister(id, create, destination: destination);

  /// Gives confirmed subscriptions the same lifetime as a registered driver.
  VoidCallback observe<T>(
    ProviderListenable<T> provider,
    void Function(T) accept,
  ) {
    final subscription = ref.listen(
      provider,
      (_, next) => accept(next),
      fireImmediately: true,
    );
    return subscription.close;
  }

  /// Creates domain adapters with the authenticated owner's provider lifetime.
  D getOrRegisterScoped<D extends WorkDriver>(
    WorkDriverId id,
    D Function(Ref owner) create, {
    WorkDestination Function(Ref owner)? destination,
  }) =>
      getOrRegister(id, () => create(ref), destination: destination?.call(ref));

  @override
  WorkLease lease(WorkDriverId driver) => _activeSession.lease(driver);

  @override
  bool discard(WorkEntryId entry) => _activeSession.discard(entry);

  @override
  Future<void> open(WorkEntryId entry) => _activeSession.open(entry);
}

/// Exposes the stable command owner without exposing its scoped session.
///
/// Callers use this provider for commands so they do not retain a session that
/// may have been invalidated by authentication or organization changes.
@Riverpod(keepAlive: true)
LocalWorkCommands localWorkController(Ref ref) {
  ref.watch(localWorkProvider);
  return ref.watch(localWorkProvider.notifier);
}
