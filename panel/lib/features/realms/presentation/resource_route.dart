import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The realm home: the surface of the root's first section.
@RoutePage()
class RealmHomePage extends ConsumerWidget {
  const RealmHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(selectedAuthoringScopeProvider);
    if (scope == null) return const SizedBox.shrink();
    final section = ref.watch(routedResourceProvider(scope));
    return _SurfaceState(
      scope: scope,
      missing: "This realm has no sections yet",
      surface: section == null
          ? null
          : ResourceSurface(scope: scope, resource: section),
    );
  }
}

/// The surface of one resource: its workspace, or its inspector when its type
/// declares no workspace.
@RoutePage()
class ResourcePage extends ConsumerWidget {
  const ResourcePage({
    @PathParam("resourceId") required this.resourceId,
    super.key,
  });

  final String resourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(selectedAuthoringScopeProvider);
    if (scope == null) return const SizedBox.shrink();
    ref.listen(
      workingAuthoringDocumentProvider(scope),
      (before, after) => _leaveWhenDeleted(context, ref, scope, before, after),
    );
    // Going to another resource keeps the route, and only changes what it opens.
    return XRayReplayDock(
      scope: scope,
      child: PageSwitch(
        page: resourceId,
        // The film stays dark while the page changes under it.
        covers: ref.watch(
          xRayReplayingProvider(scope).select((it) => it != null),
        ),
        child: ResourceSurface(
          scope: scope,
          resource: skir.ResourceId(value: resourceId),
        ),
      ),
    );
  }

  /// Goes to the nearest place that is left when somebody else deleted this one.
  /// What a person deletes in this panel finds its own way.
  void _leaveWhenDeleted(
    BuildContext context,
    WidgetRef ref,
    AuthoringScope scope,
    AsyncValue<AuthoringDocument>? before,
    AsyncValue<AuthoringDocument> after,
  ) {
    final resource = skir.ResourceId(value: resourceId);
    final record = before?.value?.resource(resource);
    final now = after.value;
    final saved = ref.read(confirmedAuthoringDocumentProvider(scope)).value;
    if (record == null ||
        now == null ||
        now.entry(resource) != null ||
        saved?.entry(resource) != null ||
        ref.read(routedResourceIdProvider) != resource) {
      return;
    }
    final name = before!.value!.catalog.appearanceOf(record).name;
    Teller.of(context).problem("Somebody deleted $name");
    unawaited(
      ref
          .read(realmSurfaceNavigationProvider)
          .recoverRemovedRoute(
            scope,
            before.value!,
            now,
            isCurrent: () => context.mounted,
          ),
    );
  }
}

/// Shows [resource] as the routed resource of [scope]: the way around above
/// its workspace or, without one, its inspector. The first creation is the
/// surface's main action: a floating button over the body and a shortcut that
/// works anywhere on the surface.
class ResourceSurface extends HookConsumerWidget {
  const ResourceSurface({
    required this.scope,
    required this.resource,
    super.key,
  });

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(resourceSurfaceLayoutProvider(scope, resource));
    final routed = ref.watch(routedResourceProvider(scope)) == resource;
    final active = routed && layout != null && !PageSwitch.leaves(context);
    final owner = ref.watch(followPaneProvider(scope).notifier);
    final pane = useMemoized(() => const Uuid().v4(), [
      scope,
      resource,
      active,
    ]);
    useEffect(() {
      if (!active) return null;
      var mounted = true;
      // The app bar is above the route. Register only after the pane mounts.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) owner.mount(pane);
      });
      return () {
        mounted = false;
        scheduleMicrotask(() => owner.retire(pane));
      };
    }, [owner, active, pane]);
    void remember() {
      if (ref.read(routedResourceProvider(scope)) != resource) return;
      ref.read(leftPagesProvider(scope)).select(resource, [
        for (final id in ref.read(selectionProvider))
          if (id is AuthoringResourceIdentifier && id.scope == scope)
            id.resourceId,
      ]);
    }

    useEffect(() {
      if (!active) return null;
      // Providers may not change while the page builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final brought = ref
            .read(leftPagesProvider(scope))
            .takeBrought(resource);
        final selection = ref.read(selectionProvider.notifier);
        // Who came for something else on the page keeps that.
        if (brought.isNotEmpty &&
            ref
                .read(selectionProvider)
                .every((it) => it.id == resource.value)) {
          selection.selectAll([
            for (final id in brought)
              AuthoringResourceIdentifier.inScope(scope, id),
          ]);
        }
        remember();
        ref.read(realmJourneyProvider(scope).notifier).arrived(resource);
        ref
            .read(recentPlacesProvider(scope).notifier)
            .opened(resource, clock.now());
      });
      return null;
    }, [scope, resource, active]);
    if (active) {
      ref.listen(selectionProvider, (_, _) => remember());
      ref.listen(playerFollowProvider(scope).select((it) => it.pick), (
        _,
        pick,
      ) {
        if (pick == null ||
            // Who looks back at a run is not taken away from it.
            ref.read(xRayReplayingProvider(scope)) != null ||
            ref.read(chosenTargetProvider(scope))?.session != pick.player ||
            ref.read(followPaneProvider(scope)) != pane ||
            ref.read(routedResourceProvider(scope)) != resource) {
          return;
        }
        final id = pick.event.recordFields?["resource"]?.text;
        if (id == null) return;
        unawaited(
          ref
              .read(realmSurfaceNavigationProvider)
              .open(scope, skir.ResourceId(value: id)),
        );
      });
    }
    return _SurfaceState(
      scope: scope,
      missing: "This resource is no longer available",
      surface: layout == null ? null : _surface(context, ref, layout),
    );
  }

  Widget _surface(
    BuildContext context,
    WidgetRef ref,
    ResourceSurfaceLayout layout,
  ) {
    final canvas = layout == ResourceSurfaceLayout.canvas;
    final workspace = canvas || layout == ResourceSurfaceLayout.workspace;
    final editing = ref.watch(realmEditingProvider(scope));
    final commands = ref.watch(authoredResourceCommandsProvider(scope));
    final creation = ref
        .watch(resourceCreationFieldsProvider(scope, resource))
        .firstOrNull;
    // Nobody adds to what already happened.
    final replays = ref.watch(
      xRayReplayingProvider(scope).select((it) => it != null),
    );
    final shelf = ref.watch(shelfOfProvider(scope, resource));
    final firstDay = workspace
        ? ref.watch(firstDayOfProvider(scope, resource))
        : null;
    void open(skir.ResourceId target) =>
        ref.read(realmSurfaceNavigationProvider).open(scope, target);
    final body = AuthoredResourceInspection(
      key: ValueKey((resource, workspace)),
      resource: resource,
      workspace: editing,
      commands: commands,
      role: workspace
          ? skir.PresentationRole.workspace
          : skir.PresentationRole.inspector,
      routedResource: resource,
      openResource: open,
    );
    final edge = canvas ? PagePane.roomOf(context) : EdgeInsets.zero;
    final content = Padding(
      padding: canvas && firstDay == null && shelf == null
          ? EdgeInsets.zero
          : (edge + EdgeInsets.all(context.spacing.space2)).copyWith(
              // Cards go on to the edge of the page.
              bottom: shelf == null ? null : 0,
            ),
      child: ClearsSelection(
        child:
            (firstDay == null ? null : FirstDayView(firstDay)) ??
            (shelf != null
                ? ResourceShelf(
                    key: ValueKey(resource),
                    scope: scope,
                    owner: shelf,
                    cards: body,
                  )
                : workspace
                ? body
                : SingleChildScrollView(
                    key: const PageStorageKey("inspector"),
                    // The main action floats over the end of the page.
                    padding: EdgeInsets.only(
                      bottom: creation == null ? 0 : PageAction.roomBelow,
                    ),
                    child: Rises(child: body),
                  )),
      ),
    );
    return PagePane(
      id: "resource",
      fills: canvas,
      child: PageStorage(
        bucket: ref.watch(leftPagesProvider(scope)).viewOf(resource),
        child: Material(
          child: _Carries(
            child: ManagedActionSet(
              shortcuts: [
                if (creation != null && !replays)
                  ActionShortcut(
                    command: ItemCommands.create,
                    label: creation.label,
                    description: creation.label,
                    priority: 100,
                    icon: const Icon(Icons.add),
                    onInvoke: (_) => ref.createSelectedResource(
                      context: context,
                      aim: creation.aim,
                    ),
                  ),
              ],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PlaceBar(scope: scope, resource: resource),
                  Expanded(
                    child: _AbovePath(
                      floats: canvas,
                      path: PlacePath(scope: scope, resource: resource),
                      child: switch (creation) {
                        final creation? => Stack(
                          children: [
                            Positioned.fill(child: content),
                            PageAction(
                              child: _Away(
                                away: replays,
                                child: Button(
                                  label: creation.label,
                                  busyLabel: "Creating",
                                  icon: const Icon(Icons.add_rounded),
                                  strength: ButtonStrength.solid,
                                  size: ButtonSize.large,
                                  command: ItemCommands.create,
                                  onPressed: () => ref.createSelectedResource(
                                    context: context,
                                    aim: creation.aim,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        null => content,
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Takes [child] out of the way for as long as it is of no use.
class _Away extends StatelessWidget {
  const _Away({required this.away, required this.child});

  final bool away;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeInteraction(
    excluding: away,
    child: AnimatedOpacity(
      opacity: away ? 0 : 1,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      child: child,
    ),
  );
}

/// Tells the page when a person carries a resource, wherever they took it.
class _Carries extends ConsumerWidget {
  const _Carries({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final held = ref.watch(resourceInHandProvider);
    return Carrying(
      carries: held != null,
      pointer: held?.at,
      aside: held == null ? null : () => held.aside,
      child: child,
    );
  }
}

/// Puts [path] below [child]. A canvas that [floats] runs on under it, and what
/// floats over that canvas stays above the path.
class _AbovePath extends StatelessWidget {
  const _AbovePath({
    required this.floats,
    required this.path,
    required this.child,
  });

  final bool floats;
  final Widget path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!floats) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: child),
          path,
        ],
      );
    }
    final room = PageRoom.of(context);
    final height = PlacePath.heightOf(context);
    final ground = context.colors.canvas;
    return Stack(
      children: [
        Positioned.fill(
          child: PageRoom(
            room: room.copyWith(bottom: room.bottom + height),
            child: child,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: StaysAbove(
            child: StepsAside(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, 0.45],
                    colors: [ground.withValues(alpha: 0), ground],
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    room.left,
                    context.spacing.space2,
                    room.right,
                    room.bottom / 2,
                  ),
                  child: path,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows [surface], or without one why there is none: the document is loading,
/// failed, or lacks the resource.
class _SurfaceState extends ConsumerWidget {
  const _SurfaceState({
    required this.scope,
    required this.missing,
    required this.surface,
  });

  final AuthoringScope scope;
  final String missing;
  final Widget? surface;

  @override
  Widget build(BuildContext context, WidgetRef ref) => StateSwitch(
    content: surface,
    cover: surface == null
        ? _reason(ref.watch(workingAuthoringDocumentProvider(scope)))
        : null,
  );

  Widget _reason(AsyncValue<Object?> document) => switch (document) {
    AsyncValue(:final error?) => ErrorScreen(
      title: "This Realm cannot be edited right now",
      details: "$error",
      behind: const ResourceSample(),
    ),
    AsyncValue(hasValue: false) => const Shimmer(
      label: "this Realm",
      child: ResourceSample(),
    ),
    _ => StandIn(title: missing, behind: const ResourceSample()),
  };
}
