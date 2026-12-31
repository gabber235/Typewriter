import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_surface_navigation.freezed.dart";
part "realm_surface_navigation.g.dart";

/// The resource the resource route opens, from its route parameter.
@riverpod
skir.ResourceId? routedResourceId(Ref ref) {
  final id = ref.watch(routeParamProvider("resourceId"));
  return id == null ? null : skir.ResourceId(value: id);
}

/// The resource the realm route of [scope] shows: the routed resource, or the
/// first section on the realm home. Null outside the realm route.
@riverpod
skir.ResourceId? routedResource(Ref ref, AuthoringScope scope) {
  if (ref.watch(realmIdProvider) != scope.realmId) return null;
  final routed = ref.watch(routedResourceIdProvider);
  if (routed != null) return routed;
  return ref.watch(
    workingAuthoringDocumentProvider(scope)
        .select((document) => document.value?.homeSection),
  );
}

/// Whether the realm shell shows the side inspector beside [scope]'s routed
/// resource. A resource without a workspace shows its inspector in the main
/// area instead.
@riverpod
bool showsSideInspector(Ref ref, AuthoringScope scope) {
  final routed = ref.watch(routedResourceProvider(scope));
  if (routed == null) return true;
  return ref.watch(
    workingAuthoringDocumentProvider(scope).select(
      (document) => switch (document.value) {
        final value? => switch (value.resource(routed)) {
          final record? => value.catalog.declaresPresentation(
            record.configuration,
            skir.PresentationRole.workspace,
          ),
          null => true,
        },
        null => true,
      },
    ),
  );
}

/// The section of the realm root that holds [scope]'s routed resource, which
/// the shell sidebar marks as routed.
@riverpod
skir.ResourceId? routedSection(Ref ref, AuthoringScope scope) {
  final routed = ref.watch(routedResourceProvider(scope));
  if (routed == null) return null;
  return ref.watch(
    workingAuthoringDocumentProvider(scope)
        .select((document) => document.value?.surfaceTrail(routed).firstOrNull),
  );
}

/// What the surface of a routed resource shows.
enum ResourceSurfaceLayout {
  workspace,

  /// A workspace that is one graph, which runs on to the edge of the page.
  canvas,

  /// For a type that declares no workspace.
  inspector,
}

extension on CheckedEditorCatalog {
  bool isCanvas(skir.TypeSelection type) =>
      switch (selectPresentation(type, skir.PresentationRole.workspace)) {
        SelectedEditorPresentation(:final material) =>
          material.layout.onlyResources?.layout
              is skir.ResourcesLayout_graphWrapper,
        _ => false,
      };
}

/// The layout of [resource]'s surface in [scope], or null while the resource
/// is unavailable. Selects only the layout, so edits that keep it do not
/// rebuild the surface.
@riverpod
ResourceSurfaceLayout? resourceSurfaceLayout(
  Ref ref,
  AuthoringScope scope,
  skir.ResourceId resource,
) => ref.watch(
  workingAuthoringDocumentProvider(scope).select(
    (document) => switch (document.value) {
      final value? => switch (value.resource(resource)) {
        final record?
            when value.catalog.declaresPresentation(
              record.configuration,
              skir.PresentationRole.workspace,
            ) =>
          value.catalog.isCanvas(record.configuration)
              ? ResourceSurfaceLayout.canvas
              : ResourceSurfaceLayout.workspace,
        _? => ResourceSurfaceLayout.inspector,
        null => null,
      },
      null => null,
    },
  ),
);

/// One owning link field of a resource whose members a person may create,
/// such as the pages of a Book.
@freezed
abstract class ResourceCreationField with _$ResourceCreationField {
  const factory ResourceCreationField({
    /// The owning link field a created member joins.
    required skir.ValueLocation owner,
    required skir.TypeDefinitionId type,

    /// The action label, such as "New page".
    required String label,
  }) = _ResourceCreationField;

  const ResourceCreationField._();

  CreationAim get aim => CreationAim(type: type, owner: owner);
}

/// The owning link fields of [resource] whose members a person may create, in
/// field order. Depends only on the resource's type and the catalog.
@riverpod
List<ResourceCreationField> resourceCreationFields(
  Ref ref,
  AuthoringScope scope,
  skir.ResourceId resource,
) {
  final document = workingAuthoringDocumentProvider(scope);
  final configuration = ref.watch(
    document.select((value) => value.value?.resource(resource)?.configuration),
  );
  final catalog = ref.watch(document.select((value) => value.value?.catalog));
  if (configuration == null || catalog == null) return const [];
  return [
    for (final field in catalog.owningFields(configuration))
      if (field.memberType case final memberType?
          when catalog.createsWithoutTypeArguments(memberType))
        ResourceCreationField(
          owner: skir.ValueLocation(resource: resource, path: field.path),
          type: memberType,
          label: "New ${catalog.typeDefinitionName(memberType).inSentence}",
        ),
  ];
}

/// What the sidebar lists inside a realm: the realm's sections, or while
/// [navigator] is set what belongs to that resource, such as the pages of a
/// Book. [owner] is where the way back leads.
@freezed
abstract class RealmSidebarPlace with _$RealmSidebarPlace {
  const factory RealmSidebarPlace({
    skir.ResourceId? navigator,
    skir.ResourceId? owner,
  }) = _RealmSidebarPlace;
}

/// The place of [scope]'s sidebar, or null while the realm loads.
@riverpod
RealmSidebarPlace? realmSidebarPlace(Ref ref, AuthoringScope scope) {
  final routed = ref.watch(routedResourceProvider(scope));
  return ref.watch(
    workingAuthoringDocumentProvider(scope).select((document) {
      final value = document.value;
      if (value == null) return null;
      final navigator = routed == null || value.entry(routed) == null
          ? null
          : value.railNavigator(routed);
      if (navigator == null) return const RealmSidebarPlace();
      final trail = value.surfaceTrail(navigator);
      return RealmSidebarPlace(
        navigator: navigator,
        owner: trail.length > 1 ? trail[trail.length - 2] : null,
      );
    }),
  );
}

/// Moves the panel to the surface of a resource through [SurfaceNavigator].
///
/// Every operation navigates first and selects afterwards, so selection
/// changes never race a route still showing another surface. Each step rechecks
/// [isCurrent], letting a newer navigation supersede this one.
class RealmSurfaceNavigation {
  const RealmSurfaceNavigation(this.ref);

  final Ref ref;

  PageRouteInfo<Object?> _surface(AuthoringScope scope, SurfaceTarget target) =>
      ref.read(realmRoutesProvider).surface(scope, target);

  /// Opens the nearest surface of [resource] and selects the resource inside
  /// it, or the routed resource itself. Without [selects] the selection stays as
  /// it is, and so does the room beside the page. Returns false when the
  /// resource is unknown or the navigation was superseded.
  Future<bool> open(
    AuthoringScope scope,
    skir.ResourceId resource, {
    bool Function()? isCurrent,
    bool selects = true,
  }) async {
    bool current() => ref.mounted && (isCurrent?.call() ?? true);
    final document = ref.read(workingAuthoringDocumentProvider(scope)).value;
    if (document == null || document.entry(resource) == null || !current()) {
      return false;
    }
    final target = document.open(resource);
    await ref
        .read(navigationRouterProvider)
        .navigate(_surface(scope, target), isCurrent: isCurrent);
    if (!current()) return false;
    if (!selects) return true;
    final selected = switch (target) {
      HomeTarget(:final selected) => selected,
      ResourceTarget(:final routed, :final selected) => selected ?? routed,
    };
    ref.read(selectionProvider.notifier).selectAll([
      if (selected != null)
        AuthoringResourceIdentifier.inScope(scope, selected),
    ]);
    return true;
  }

  /// Opens the surface of [location]'s resource, then reveals its control.
  Future<bool> reveal(
    AuthoringScope scope,
    skir.ValueLocation location, {
    bool Function()? isCurrent,
  }) async {
    if (!await open(scope, location.resource, isCurrent: isCurrent)) {
      return false;
    }
    if (!ref.mounted || !(isCurrent?.call() ?? true)) return false;
    ref
        .read(realmLocationRevealProvider(scope))
        .request(location, isCurrent: isCurrent);
    return true;
  }

  /// Returns to the nearest surviving owner when the routed resource
  /// disappears between [before] and [after].
  Future<void> recoverRemovedRoute(
    AuthoringScope scope,
    AuthoringDocument before,
    AuthoringDocument after, {
    required bool Function() isCurrent,
  }) async {
    final routed = ref.read(routedResourceIdProvider);
    if (routed == null || after.entry(routed) != null || !isCurrent()) return;
    for (final owner in before.relations.ownerPath(routed).owners) {
      if (after.entry(owner) == null) continue;
      if (await open(scope, owner, isCurrent: isCurrent)) return;
      if (!isCurrent()) return;
    }
    await ref
        .read(navigationRouterProvider)
        .navigate(
          _surface(scope, const SurfaceTarget.home()),
          isCurrent: isCurrent,
        );
  }

  /// Reveals [resource]'s inspector with keyboard focus on its first field.
  void _inspect(
    AuthoringScope scope,
    skir.ResourceId resource,
    bool Function() isCurrent,
  ) => ref
      .read(realmLocationRevealProvider(scope))
      .request(
        skir.ValueLocation(resource: resource, path: editorRootPath),
        presentation: skir.PresentationRole.inspector,
        isCurrent: isCurrent,
      );

  /// Performs a navigation action of a presentation or resource operation.
  Future<void> navigate(
    AuthoringScope scope,
    skir.ResourceId resource,
    skir.ResourceNavigationMode mode, {
    required bool Function() isCurrent,
  }) async {
    final id = AuthoringResourceIdentifier.inScope(scope, resource);
    if (mode == skir.ResourceNavigationMode.open) {
      await open(scope, resource, isCurrent: isCurrent);
    } else if (mode == skir.ResourceNavigationMode.edit) {
      if (!isCurrent() ||
          ref
                  .read(workingAuthoringDocumentProvider(scope))
                  .value
                  ?.entry(resource) ==
              null) {
        return;
      }
      // A surface without a side inspector shows only the routed resource's
      // inspector, so another resource is inspected on its own surface.
      if (ref.read(routedResourceProvider(scope)) != resource &&
          !ref.read(showsSideInspectorProvider(scope))) {
        await ref
            .read(navigationRouterProvider)
            .navigate(
              _surface(scope, SurfaceTarget.resource(routed: resource)),
              isCurrent: isCurrent,
            );
        if (!isCurrent()) return;
        ref.read(selectionProvider.notifier).selectAll([id]);
        // The pushed surface focuses itself while it is shown, so the
        // inspector is revealed once the surface settled; revealing it sooner
        // would lose focus to the surface again.
        unawaited(
          ref.read(routeSettlingProvider).settled(isCurrent: isCurrent).then((
            _,
          ) {
            if (ref.mounted && isCurrent()) {
              _inspect(scope, resource, isCurrent);
            }
          }),
        );
        return;
      }
      ref.read(selectionProvider.notifier).selectAll([id]);
      _inspect(scope, resource, isCurrent);
    } else if (mode == skir.ResourceNavigationMode.reveal) {
      await reveal(
        scope,
        skir.ValueLocation(resource: resource, path: editorRootPath),
        isCurrent: isCurrent,
      );
    } else {
      throw StateError("The navigation mode is unavailable");
    }
  }
}

/// Kept alive: navigation outlives the widget or provider that started it.
@Riverpod(keepAlive: true)
RealmSurfaceNavigation realmSurfaceNavigation(Ref ref) =>
    RealmSurfaceNavigation(ref);

@riverpod
PortableLocationRevealController realmLocationReveal(
  Ref ref,
  AuthoringScope scope,
) {
  final controller = PortableLocationRevealController();
  ref.onDispose(controller.dispose);
  return controller;
}

/// Owns one standalone creation action through preparation and reveal.
/// Prompt dismissal is pageless and does not supersede its route intent.
final class ResourceCreationNavigationIntent {
  ResourceCreationNavigationIntent(Ref ref)
    : _ref = ref,
      _router = ref.read(navigationRouterProvider),
      _navigation = ref.read(navigationRouterProvider).navigationRevision,
      _selection = ref.read(selectionProvider),
      _scope = ref.read(selectedAuthoringScopeProvider);

  final Ref _ref;
  final NavigationRouter _router;
  final int _navigation;
  final AuthoringScope? _scope;
  List<SelectableIdentifier> _selection;
  bool _revealing = false;

  bool get isCurrent =>
      _ref.mounted &&
      _ref.read(selectedAuthoringScopeProvider) == _scope &&
      identical(_ref.read(selectionProvider), _selection) &&
      (_router.navigationRevision == _navigation ||
          _revealing && _router.navigationRevision == _navigation + 1);

  /// Opens the created resource's surface and its inspector, ready to
  /// type its name, or its first field when it has none.
  Future<void> reveal(AuthoringResourceIdentifier resource) async {
    if (!isCurrent) return;
    _revealing = true;
    final opened = await _ref
        .read(realmSurfaceNavigationProvider)
        .open(resource.scope, resource.resourceId, isCurrent: () => isCurrent);
    if (!opened || !_ref.mounted) return;
    // Opening selected the created resource; later reveals follow that state.
    _selection = _ref.read(selectionProvider);
    final document = _ref.read(realmEditingProvider(resource.scope)).document;
    final created = document.resource(resource.resourceId);
    final name = created == null
        ? null
        : document.catalog.nameFieldOf(created.configuration);
    _ref
        .read(realmLocationRevealProvider(resource.scope))
        .request(
          skir.ValueLocation(
            resource: resource.resourceId,
            path: name ?? editorRootPath,
          ),
          presentation: skir.PresentationRole.inspector,
          typing: true,
          isCurrent: () => isCurrent,
        );
    _writeInPlace(resource);
  }

  /// What is written where it stands starts empty, so its writer goes on there.
  void _writeInPlace(AuthoringResourceIdentifier created) {
    final document = _ref.read(realmEditingProvider(created.scope)).document;
    final record = document.resource(created.resourceId);
    if (record == null ||
        record.graphRect(document.catalog) == null ||
        !document.catalog.isWrittenInPlace(record.configuration)) {
      return;
    }
    _ref
        .read(writingInPlaceProvider(created.scope).notifier)
        .start(created.resourceId);
  }
}

extension ResourceCreationAction on ResourceCreationSession {
  ResourceCreationNavigationIntent beginNavigation() =>
      ResourceCreationNavigationIntent(ref);

  Future<AuthoringResourceIdentifier?> createAndReveal({
    required BuildContext context,
    required ResourceCreationRequest request,
    CreationContext? creationContext,
    void Function(AuthoringEdit edit, skir.ResourceId created)? also,
  }) async {
    final intent = beginNavigation();
    final resource = await create(
      context: context,
      request: request,
      creationContext: creationContext,
      also: also,
    );
    if (resource != null) await intent.reveal(resource);
    return resource;
  }
}
