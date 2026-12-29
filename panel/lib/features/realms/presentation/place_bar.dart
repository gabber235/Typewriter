import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "place_bar.g.dart";

/// Counts how often a person asked for what they opened last with the
/// keyboard. The bar of the open place answers with its menu.
@riverpod
class RecentAsked extends _$RecentAsked {
  @override
  int build(AuthoringScope scope) => 0;

  void ask() => state++;
}

/// The bar above a page: the way a person came and the places they keep at
/// hand. Without a form that stands here there is no bar, and the page gets its
/// room.
class PlaceBar extends ConsumerWidget {
  const PlaceBar({required this.scope, required this.resource, super.key});

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = switch (ref.watch(placeFormProvider)) {
      PlaceForm.tray => PlaceTray(scope: scope),
      PlaceForm.tabs => PlaceTabs(scope: scope),
      PlaceForm.board => null,
    };
    if (places == null) return const SizedBox.shrink();
    final room = PageRoom.of(context);
    return Padding(
      padding:
          room.copyWith(bottom: 0) +
          EdgeInsets.fromLTRB(
            context.spacing.space1,
            context.spacing.space1,
            context.spacing.space2,
            context.spacing.space1,
          ),
      child: Row(
        children: [
          PlaceWay(scope: scope, resource: resource),
          SizedBox(width: context.spacing.space2),
          Expanded(child: places),
          PlaceExtras(scope: scope, resource: resource),
        ],
      ),
    );
  }
}

/// Back, forward and what a person opened last. A phone goes back by itself.
class PlaceWay extends HookConsumerWidget {
  const PlaceWay({required this.scope, required this.resource, super.key});

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentKey = useGlobalKey();
    final way = ref.watch(realmJourneyProvider(scope));
    final actions = PlaceActions(
      context,
      ref,
      scope,
      ref.watch(placeFormProvider).shelf,
    );

    Future<void> showRecent() async {
      final box = recentKey.currentContext?.findRenderObject();
      if (box is! RenderBox) return;
      final chosen = await showMenuAt<skir.ResourceId>(
        context,
        box.localToGlobal(box.size.bottomLeft(Offset.zero)),
        label: "Stay here",
        builder: (context) => _RecentMenu(
          scope: scope,
          current: resource,
          onChosen: (id) => Navigator.of(context).pop(id),
        ),
      );
      if (chosen == null || !context.mounted) return;
      await ref
          .read(placeTravelProvider(scope).notifier)
          .go(RealmPlace(open: chosen));
    }

    ref.listen(recentAskedProvider(scope), (_, _) {
      if (ref.read(routedResourceProvider(scope)) == resource) {
        unawaited(showRecent());
      }
    });

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!context.isMobile) ...[
          Button.icon(
            label: "Back",
            command: PlaceCommands.back,
            size: ButtonSize.small,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: way.before == null ? null : () => actions.step(-1),
          ),
          Button.icon(
            label: "Forward",
            command: PlaceCommands.forward,
            size: ButtonSize.small,
            icon: const Icon(Icons.arrow_forward_rounded),
            onPressed: way.after == null ? null : () => actions.step(1),
          ),
        ],
        Button.icon(
          key: recentKey,
          label: "Opened last",
          command: PlaceCommands.recent,
          size: ButtonSize.small,
          icon: const Icon(Icons.schedule_rounded),
          onPressed: () => unawaited(showRecent()),
        ),
      ],
    );
  }
}

/// What is wrong in the open place, and what else can be made there beside its
/// main action.
class PlaceExtras extends ConsumerWidget {
  const PlaceExtras({required this.scope, required this.resource, super.key});

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = ref.watch(resourceIssuesProvider(scope)).value;
    final creations = ref.watch(
      resourceCreationFieldsProvider(scope, resource),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ResourceIssueBadge(
          issues: issues?.about(resource) ?? const [],
          checking: issues?.checking ?? true,
          unavailable: issues?.unavailable ?? false,
        ),
        for (final creation in creations.skip(1))
          Button(
            label: creation.label,
            size: ButtonSize.small,
            icon: const Icon(Icons.add_rounded),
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

/// What a person opened last, with where each of them belongs.
class _RecentMenu extends ConsumerWidget {
  const _RecentMenu({
    required this.scope,
    required this.current,
    required this.onChosen,
  });

  final AuthoringScope scope;
  final skir.ResourceId current;
  final ValueChanged<skir.ResourceId> onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    final entries = <ChoiceMenuEntry>[];
    for (final place in ref.watch(recentPlacesProvider(scope))) {
      if (entries.length == 20) break;
      if (place.resource == current) continue;
      final record = document?.resource(place.resource);
      if (document == null || record == null) continue;
      final look = document.catalog.appearanceOf(record);
      final trail = document.surfaceTrail(place.resource);
      final owner = trail.length < 2
          ? null
          : document.resource(trail[trail.length - 2]);
      entries.add(
        ChoiceMenuEntry(
          label: look.name,
          icon: ResourceIcon(icon: look.icon, color: look.accentColor),
          detail: owner == null
              ? null
              : Text(
                  document.catalog.appearanceOf(owner).name,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: context.colors.contentSecondary),
                ),
          onSelected: () => onChosen(place.resource),
        ),
      );
    }
    return ChoiceMenu(
      searchHint: "Search what you opened",
      emptyMessage: "Books and pages you open show up here",
      width: 360,
      sections: [ChoiceMenuSection(entries: entries)],
    );
  }
}
