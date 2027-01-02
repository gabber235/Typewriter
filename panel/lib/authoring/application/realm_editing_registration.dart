import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_editing_registration.g.dart";

@riverpod
AsyncValue<AuthoringDocument> confirmedAuthoringDocument(
  Ref ref,
  AuthoringScope scope,
) {
  final state = ref.watch(
    authoringSessionProvider(scope.organizationId, scope.realmId),
  );
  final document = state.confirmedDocument;
  if (document != null) return AsyncData(document);
  if (state.failure case final error?) {
    return AsyncError(error, StackTrace.current);
  }
  return const AsyncLoading();
}

@riverpod
RealmEditPersistence realmEditPersistence(Ref ref, AuthoringScope scope) {
  AuthoringSession session() => ref.read(
    authoringSessionProvider(scope.organizationId, scope.realmId).notifier,
  );
  return RealmEditPersistence(
    request: (commit) => session().prepareCommit(commit),
    reservations: (edits) => {
      for (final edit in edits)
        for (final resource in edit.editedResources)
          (scope.organizationId, scope.realmId, resource),
    },
    observe: () async {
      await session().refresh();
      return ref
              .read(
                authoringSessionProvider(scope.organizationId, scope.realmId),
              )
              .confirmedDocument ??
          (throw StateError("Current Realm values are unavailable"));
    },
  );
}

/// Registers one editing driver per authoring scope in the application local work owner.
///
/// Confirmed session updates feed the retained workspace. Widget providers acquire
/// leases to that driver, so route and inspector disposal do not discard its journal.
/// The destination supplies a route back to the Realm when pending work needs review.
extension RealmEditingRegistration on LocalWork {
  EditingWorkDriver<AuthoringDocument, RealmPreparedEdit>
  getOrRegisterRealmEditing(
    AuthoringScope scope,
  ) => getOrRegisterScoped(WorkDriverId(domain: "authoring", scope: scope), (
    ref,
  ) {
    final persistence = ref.listen(
      realmEditPersistenceProvider(scope),
      (_, _) {},
    );
    late final EditingWorkspace<AuthoringDocument, RealmPreparedEdit> workspace;
    final subscription = ref.listen(
      confirmedAuthoringDocumentProvider(scope),
      (_, next) => workspace.observe(next),
    );
    // A new workspace starts from the saved document the session already
    // holds, so it is ready as soon as it exists; later values and a
    // failure it holds now arrive through the workspace's inbox. The
    // provider holds a document or a failure, never both, so a start from
    // the document drops no failure.
    final current = subscription.read();
    workspace = EditingWorkspace<AuthoringDocument, RealmPreparedEdit>(
      model: const RealmEditModel(),
      persistence: persistence.read(),
      submissions: this,
      initial: current.value,
    );
    if (current.value == null) workspace.observe(current);
    return EditingWorkDriver(
      id: WorkDriverId(domain: "authoring", scope: scope),
      workspace: workspace,
      onDispose: () {
        subscription.close();
        persistence.close();
      },
      reviewFactory: (id) => WorkReviewContent(
        body: RealmEditingReview(
          workspace: RealmEditing.fromWorkspace(workspace),
          id: id,
        ),
      ),
    );
  }, destination: (ref) => RealmWorkDestination.of(ref, scope));
}

@riverpod
RealmEditing realmEditing(Ref ref, AuthoringScope scope) {
  ref
    ..watch(localWorkScopeProvider)
    ..watch(localWorkControllerProvider);
  final work = ref.read(localWorkProvider.notifier);
  final driver = work.getOrRegisterRealmEditing(scope);
  final lease = work.lease(driver.id);
  ref.onDispose(lease.release);
  return RealmEditing.fromWorkspace(driver.workspace);
}

@riverpod
EditingState<AuthoringDocument> realmEditingState(
  Ref ref,
  AuthoringScope scope,
) {
  final workspace = ref.watch(realmEditingProvider(scope))
    ..addListener(ref.invalidateSelf);
  ref.onDispose(() => workspace.removeListener(ref.invalidateSelf));
  return workspace.state;
}

/// The resources with edits that are not saved yet.
@riverpod
Set<skir.ResourceId> resourcesWithWork(Ref ref, AuthoringScope scope) => {
  for (final group in ref.watch(realmEditingStateProvider(scope)).groups.values)
    ...group.resources.whereType<skir.ResourceId>(),
};

@riverpod
AsyncValue<AuthoringDocument> workingAuthoringDocument(
  Ref ref,
  AuthoringScope scope,
) {
  final state = ref.watch(realmEditingStateProvider(scope));
  if (state.working case final document?) return AsyncData(document);
  if (state.failure case final error?) {
    return AsyncError(error, StackTrace.current);
  }
  return const AsyncLoading();
}

/// Hands out the working document so that it only counts as changed when
/// something that was read of it did.
final class _FollowedDocument {
  RememberedReads<AuthoringDocument>? _reads;
  AsyncValue<AuthoringDocument> _told = const AsyncLoading();

  AsyncValue<AuthoringDocument> _follow(AsyncValue<AuthoringDocument> source) {
    final document = source.value;
    if (document == null) {
      _reads = null;
      return _told = source;
    }
    if (_reads?.follow(document) ?? false) return _told;
    final reads = _reads = RememberedReads(document);
    return _told = AsyncData(document.rememberedBy(reads, () => reads.now));
  }

  ProviderListenable<AsyncValue<AuthoringDocument>> of(AuthoringScope scope) =>
      workingAuthoringDocumentProvider(scope).select(_follow);
}

extension DocumentFollowing on Ref {
  /// The working document of [scope] for a provider that computes again only
  /// after an edit that changes what it read.
  AsyncValue<AuthoringDocument> watchDocument(AuthoringScope scope) =>
      watch(_FollowedDocument().of(scope));
}

/// What each widget follows. A widget also builds again for reasons of its own,
/// and then goes on with the document it has.
final _followed = Expando<Map<AuthoringScope, _FollowedDocument>>();

extension DocumentWatching on WidgetRef {
  /// The working document of [scope] for a widget that builds again only after
  /// an edit that changes what it read. It is the same one until then, so what
  /// was worked out from it can be kept.
  ///
  /// Read of it whatever is shown. What is read later, as when a button is
  /// pressed, counts as read too, and is answered by the document of that
  /// moment.
  AsyncValue<AuthoringDocument> watchDocument(AuthoringScope scope) {
    final followed = _followed[this] ??= {};
    return watch((followed[scope] ??= _FollowedDocument()).of(scope));
  }
}

@riverpod
AuthoringScope? selectedAuthoringScope(Ref ref) {
  final organization = ref.watch(organizationIdProvider);
  final realm = ref.watch(realmIdProvider);
  return organization == null || realm == null
      ? null
      : AuthoringScope(organizationId: organization, realmId: realm);
}

@riverpod
AsyncValue<AuthoringDocument> selectedWorkingAuthoringDocument(Ref ref) {
  final scope = ref.watch(selectedAuthoringScopeProvider);
  return scope == null
      ? const AsyncLoading()
      : ref.watch(workingAuthoringDocumentProvider(scope));
}

final class RealmWorkDestination extends WorkDestination {
  RealmWorkDestination(this.router, this.route, this.scope) {
    router.addListener(notifyListeners);
  }

  /// The destination of [scope], navigating to its realm route.
  factory RealmWorkDestination.of(Ref ref, AuthoringScope scope) =>
      RealmWorkDestination(
        ref.read(navigationRouterProvider),
        ref.read(realmRoutesProvider).realm(scope),
        scope,
      );

  final NavigationRouter router;

  /// The realm route [open] navigates to.
  final PageRouteInfo<Object?> route;
  final AuthoringScope scope;
  @override
  bool get isCurrent {
    final path =
        "/organization/${scope.organizationId.id}/realm/${scope.realmId.id}";
    return router.currentPath == path ||
        router.currentPath.startsWith("$path/");
  }

  @override
  Future<void> open() async {
    await router.navigate(route);
  }

  @override
  void dispose() {
    router.removeListener(notifyListeners);
    super.dispose();
  }
}
