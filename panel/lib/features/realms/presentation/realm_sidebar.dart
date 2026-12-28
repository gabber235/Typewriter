import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The sidebar inside a realm. It lists the realm's sections above [below], and
/// once a person is in something with a list of its own, such as a Book, only
/// that list and the way back.
class RealmSidebar extends ConsumerWidget {
  const RealmSidebar({
    required this.scope,
    required this.suspended,
    required this.below,
    super.key,
  });

  final AuthoringScope scope;

  /// Whether the realm is out of reach. What is [below] stays available.
  final bool suspended;

  /// What follows the sections.
  final Widget below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(realmSidebarPlaceProvider(scope));
    final navigator = place?.navigator;
    final failed = ref.watch(
      workingAuthoringDocumentProvider(scope)
          .select((document) => document.hasError),
    );
    return DrillIn(
      page: navigator ?? "sections",
      depth: navigator == null ? 0 : 1,
      child: navigator == null
          ? _SidebarPage(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StateSwitch(
                    content: place == null
                        ? null
                        : RealmSuspensionInline(
                            suspended: suspended,
                            child: RealmSectionsNavigator(scope: scope),
                          ),
                    // The page tells why when the realm cannot be read.
                    cover: place == null && !failed
                        ? const _SectionsLoading()
                        : null,
                  ),
                  below,
                ],
              ),
            )
          : RealmSuspensionInline(
              suspended: suspended,
              child: _ResourcePages(
                scope: scope,
                resource: navigator,
                owner: place?.owner,
              ),
            ),
    );
  }
}

/// One scrolling page of the sidebar with one highlight.
class _SidebarPage extends StatelessWidget {
  const _SidebarPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    primary: false,
    // Room for the focus rings.
    padding: const EdgeInsets.all(2),
    child: GlidingSelection(child: child),
  );
}

/// The shapes of the sections while the realm loads.
class _SectionsLoading extends StatelessWidget {
  const _SectionsLoading();

  @override
  Widget build(BuildContext context) => const Shimmer(
    label: "the sections",
    child: Column(
      children: [
        NavigationRowFace(icon: Icones(MaterialSymbols.book), label: "Library"),
        NavigationRowFace(icon: Icones(MaterialSymbols.key), label: "Tags"),
      ],
    ),
  );
}

/// What belongs to [resource], below its own name and the way back to its
/// [owner].
class _ResourcePages extends ConsumerWidget {
  const _ResourcePages({
    required this.scope,
    required this.resource,
    required this.owner,
  });

  final AuthoringScope scope;
  final skir.ResourceId resource;
  final skir.ResourceId? owner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routed = ref.watch(routedResourceProvider(scope));
    final shape = ref.watch(outlineShapeProvider(scope, resource));
    final heading = _ResourceHeader(
      scope: scope,
      resource: resource,
      owner: owner,
      routed: routed == resource,
    );
    if (shape == null) {
      return _SidebarPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: context.spacing.space1,
          children: [
            heading,
            AuthoredResourceNavigator(
              key: ValueKey(resource),
              scope: scope,
              resource: resource,
              routedResource: routed,
            ),
          ],
        ),
      );
    }
    return Padding(
      // Room for the focus rings.
      padding: const EdgeInsets.all(2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space1,
        children: [
          GlidingSelection(child: heading),
          Expanded(
            child: ResourceTree(
              key: ValueKey(resource),
              scope: scope,
              shape: shape,
              routed: routed,
            ),
          ),
        ],
      ),
    );
  }
}

/// The way back to the owner, the name of [resource] and what makes something
/// new in it, together on one line.
class _ResourceHeader extends ConsumerWidget {
  const _ResourceHeader({
    required this.scope,
    required this.resource,
    required this.owner,
    required this.routed,
  });

  final AuthoringScope scope;
  final skir.ResourceId resource;
  final skir.ResourceId? owner;

  /// Whether [resource] itself is open, and not something in it.
  final bool routed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(resourceAppearanceProvider(scope, resource));
    final creation = ref
        .watch(resourceCreationFieldsProvider(scope, resource))
        .firstOrNull;
    return Row(
      children: [
        SidebarWayBack(scope: scope, owner: owner),
        if (appearance != null)
          Expanded(
            child: ResourceDropTarget.at(
              scope: scope,
              destination: DropDestination.resource(resource),
              builder: (context, hover) => ResourceDropHighlight(
                hover: hover,
                child: NavigationRow(
                  icon: ResourceIcon(
                    icon: appearance.icon,
                    color: appearance.accentColor,
                  ),
                  label: appearance.label,
                  selected: routed,
                  onPressed: () => ref
                      .read(realmSurfaceNavigationProvider)
                      .open(scope, resource),
                ),
              ),
            ),
          )
        else
          const Spacer(),
        // The page of the resource has this as its main action, but on a phone
        // this list covers it.
        if (creation != null && (!routed || context.isMobile))
          Button.icon(
            label: creation.label,
            icon: const Icon(Icons.add_rounded),
            size: ButtonSize.small,
            onPressed: () => ref.createSelectedResource(
              context: context,
              type: creation.type,
              owner: creation.owner,
            ),
          ),
      ],
    );
  }
}

/// Leaves a list for the one it is part of. Dropping a resource here moves it
/// there.
class SidebarWayBack extends ConsumerWidget {
  const SidebarWayBack({required this.scope, required this.owner, super.key});

  final AuthoringScope scope;

  /// Null leads to the realm home.
  final skir.ResourceId? owner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = this.owner;
    final label = owner == null
        ? null
        : ref.watch(resourceAppearanceProvider(scope, owner))?.label;
    final row = Button.icon(
      label: "Back to ${label ?? "Home"}",
      icon: const Icon(Icons.arrow_back_rounded),
      size: ButtonSize.small,
      onPressed: () => owner == null
          ? context.router.navigate(
              ref
                  .read(realmRoutesProvider)
                  .surface(scope, const SurfaceTarget.home()),
            )
          : ref.read(realmSurfaceNavigationProvider).open(scope, owner),
    );
    if (owner == null) return row;
    return ResourceDropTarget.at(
      scope: scope,
      destination: DropDestination.resource(owner),
      builder: (context, hover) =>
          ResourceDropHighlight(hover: hover, child: row),
    );
  }
}
