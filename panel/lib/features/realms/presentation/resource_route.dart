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
    // Going to another resource keeps the route, and only changes what it opens.
    return PageSwitch(
      page: resourceId,
      child: ResourceSurface(
        scope: scope,
        resource: skir.ResourceId(value: resourceId),
      ),
    );
  }
}

/// Shows [resource] as the routed resource of [scope]: a heading from the
/// resource's appearance and owning link fields above its workspace or,
/// without one, its inspector. The first creation is the surface's main
/// action: a floating button over the body and a shortcut that works anywhere
/// in the heading and body.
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
    final active = routed && layout != null;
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
    if (active) {
      ref.listen(playerFollowProvider(scope).select((it) => it.pick), (
        _,
        pick,
      ) {
        if (pick == null ||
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
    final workspace = layout == ResourceSurfaceLayout.workspace;
    final editing = ref.watch(realmEditingProvider(scope));
    final commands = ref.watch(authoredResourceCommandsProvider(scope));
    final creation = ref
        .watch(resourceCreationFieldsProvider(scope, resource))
        .firstOrNull;
    void open(skir.ResourceId target) =>
        ref.read(realmSurfaceNavigationProvider).open(scope, target);
    final compact = context.isMobile;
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
    final content = Padding(
      padding: EdgeInsets.all(context.spacing.space2),
      child: workspace
          ? body
          : SingleChildScrollView(child: Rises(child: body)),
    );
    return Pane(
      id: "resource",
      primary: true,
      borderRadius: context.shapes.largeBorderRadius,
      margin: EdgeInsets.only(
        top: context.spacing.space2,
        left: context.spacing.space2,
        right: compact ? context.spacing.space2 : 0,
      ),
      child: Material(
        child: ManagedActionSet(
          shortcuts: [
            if (creation != null)
              ActionShortcut(
                command: ItemCommands.create,
                label: creation.label,
                description: creation.label,
                priority: 100,
                icon: const Icon(Icons.add),
                onInvoke: (_) => ref.createSelectedResource(
                  context: context,
                  type: creation.type,
                  owner: creation.owner,
                ),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ResourceHeading(scope: scope, resource: resource),
              Expanded(
                child: switch (creation) {
                  final creation? => Stack(
                    children: [
                      Positioned.fill(child: content),
                      Positioned(
                        right: context.spacing.space4,
                        bottom: context.spacing.space4,
                        child: Button(
                          label: creation.label,
                          busyLabel: "Creating",
                          icon: const Icon(Icons.add_rounded),
                          strength: ButtonStrength.solid,
                          size: ButtonSize.large,
                          command: ItemCommands.create,
                          onPressed: () => ref.createSelectedResource(
                            context: context,
                            type: creation.type,
                            owner: creation.owner,
                          ),
                        ),
                      ),
                    ],
                  ),
                  null => content,
                },
              ),
            ],
          ),
        ),
      ),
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

/// The routed resource's name, icon and accent from its appearance, the
/// issues found on it, and one creation button per owning link field whose
/// members a person may create beyond the first, which the surface offers as
/// its main action.
class ResourceHeading extends ConsumerWidget {
  const ResourceHeading({
    required this.scope,
    required this.resource,
    super.key,
  });

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(resourceAppearanceProvider(scope, resource));
    final document = workingAuthoringDocumentProvider(scope);
    final configuration = ref.watch(
      document.select(
        (value) => value.value?.resource(resource)?.configuration,
      ),
    );
    final catalog = ref.watch(document.select((value) => value.value?.catalog));
    final creations = ref.watch(
      resourceCreationFieldsProvider(scope, resource),
    );
    final issues = ref.watch(resourceIssuesProvider(scope)).value;
    if (appearance == null || configuration == null || catalog == null) {
      return const SizedBox.shrink();
    }
    final description =
        catalog.selectionDisplay(configuration)?.description ?? "";
    // Dropping resources onto the heading drops them onto the resource.
    return ResourceDropTarget.at(
      scope: scope,
      destination: DropDestination.resource(resource),
      builder: (context, hover) => ResourceDropHighlight(
        hover: hover,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            context.spacing.space4,
            context.spacing.space4,
            context.spacing.space4,
            context.spacing.space2,
          ),
          child: Row(
            spacing: context.spacing.space3,
            children: [
              ResourceIcon(
                icon: appearance.icon,
                color: appearance.accentColor,
                size: 32,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        appearance.label,
                        overflow: TextOverflow.ellipsis,
                        style: context.theme.textTheme.headlineSmall,
                      ),
                    ),
                    if (description.isNotEmpty)
                      Text(
                        description,
                        overflow: TextOverflow.ellipsis,
                        style: context.theme.textTheme.bodySmall?.copyWith(
                          color: context.colors.contentHelper,
                        ),
                      ),
                  ],
                ),
              ),
              ResourceIssueBadge(
                issues: issues?.about(resource) ?? const [],
                checking: issues?.checking ?? true,
                unavailable: issues?.unavailable ?? false,
              ),
              for (final creation in creations.skip(1))
                Button(
                  label: creation.label,
                  icon: const Icon(Icons.add),
                  onPressed: () => ref.createSelectedResource(
                    context: context,
                    type: creation.type,
                    owner: creation.owner,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
