import "package:typewriter_panel/typewriter_panel.dart";

/// The pinned places in a row, each at a number that stays the same. The pin at
/// its end keeps where a person is now.
class PlaceTray extends HookConsumerWidget {
  const PlaceTray({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rail = useMemoized(GlobalKey<PlaceRailState>.new);
    final kept = ref.watch(keptPlacesProvider(scope, PlaceShelf.pinned));
    final now = ref.watch(placeNowProvider(scope));
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    // While something is held, the next free number shows where it can go.
    final held = ref.watch(resourceInHandProvider) != null;
    if (document == null) return SizedBox(height: PlaceChip.heightOf(context));
    final actions = PlaceActions(context, ref, scope, PlaceShelf.pinned);
    final here = _current(kept, now);
    final free = kept.contains(null) ? kept.indexOf(null) : kept.length;

    return PlaceDropArea<int>(
      scope: scope,
      aimAt: (at) => switch (rail.currentState?.itemAt(at)) {
        final RealmPlace place => switch (kept.indexWhere(
          (it) => it?.place == place,
        )) {
          final index when index >= 0 => index,
          _ => null,
        },
        final int gap => gap,
        _ => free < KeptPlaces.most ? free : null,
      },
      onPlace: (place, index) => actions.keep(place, at: index),
      builder: (context, aim) => GlidingSelection(
        child: PlaceRail(
          key: rail,
          height: PlaceChip.heightOf(context),
          current: here,
          items: [
            for (final (index, one) in kept.indexed)
              if (one != null)
                _chip(context, document, actions, one, index, here, aim)
              else
                _gap(context, index, now, document, actions, aim: aim == index),
            if (held && kept.length < KeptPlaces.most)
              _gap(
                context,
                kept.length,
                now,
                document,
                actions,
                aim: aim == kept.length,
              ),
          ],
          end: _pin(
            context,
            now,
            document,
            actions,
            first: kept.isEmpty && !held,
          ),
        ),
      ),
    );
  }

  /// The pin a person is at: the one with what they selected before the one of
  /// the page around it.
  static RealmPlace? _current(List<KeptPlace?> kept, RealmPlace? now) {
    final places = kept.nonNulls.map((it) => it.place);
    return places.firstWhereOrNull((it) => it == now) ??
        places.firstWhereOrNull((it) => it.holds(now));
  }

  RailItem _chip(
    BuildContext context,
    AuthoringDocument document,
    PlaceActions actions,
    KeptPlace one,
    int index,
    RealmPlace? here,
    int? aim,
  ) {
    final look = PlaceLook.of(document, one.place, name: one.name);
    final widths = PlaceChip.widthsOf(context, look, index);
    return RailItem(
      key: one.place,
      wanted: widths.wanted,
      least: widths.least,
      child: PlaceChip(
        kept: one,
        look: look,
        index: index,
        current: one.place == here,
        aimed: aim == index,
        onPressed: () => actions.hop(index),
        menu: [
          MenuItem(
            label: "Move left",
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: index == 0
                ? null
                : () => actions.keep(one.place, at: index - 1),
          ),
          MenuItem(
            label: "Move right",
            icon: const Icon(Icons.arrow_forward_rounded),
            onPressed: index == KeptPlaces.most - 1
                ? null
                : () => actions.keep(one.place, at: index + 1),
          ),
          MenuItem(
            label: "Unpin",
            icon: const Icon(Icons.push_pin_outlined),
            onPressed: () => actions.takeOut(index),
          ),
        ],
      ),
    );
  }

  /// A number that is free. Pressing it pins the open place there.
  RailItem _gap(
    BuildContext context,
    int index,
    RealmPlace? now,
    AuthoringDocument document,
    PlaceActions actions, {
    required bool aim,
  }) => RailItem(
    key: index,
    wanted: PlaceChip.heightOf(context),
    least: PlaceChip.heightOf(context),
    child: Opacity(
      opacity: aim ? 1 : 0.55,
      child: Pressable(
        radius: context.shapes.medium,
        fill: aim ? context.colors.contentBrand.withValues(alpha: 0.22) : null,
        label: "Pin here as ${index + 1}",
        tooltip: now == null
            ? null
            : "Pin ${PlaceLook.of(document, now).name} here",
        onPressed: now == null ? null : () => actions.keepHere(at: index),
        child: Center(child: PlaceKey(index: index)),
      ),
    ),
  );

  RailItem _pin(
    BuildContext context,
    RealmPlace? now,
    AuthoringDocument document,
    PlaceActions actions, {
    required bool first,
  }) {
    final name = now == null ? null : PlaceLook.of(document, now).name;
    final pinned =
        now != null &&
        actions.ref
            .read(keptPlacesProvider(scope, PlaceShelf.pinned))
            .any((it) => it?.place == now);
    // A finger gets a button of this size.
    final button = max(44.0, PlaceChip.heightOf(context) * 1.25);
    final room = first && !context.isMobile ? 380.0 : button;
    return RailItem(
      key: "pin",
      wanted: room,
      least: button,
      child: Row(
        children: [
          Button.icon(
            label: name == null
                ? "Pin this place"
                : pinned
                ? "Unpin $name"
                : "Pin $name",
            command: PlaceCommands.pin,
            size: ButtonSize.small,
            icon: Icon(
              pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            ),
            onPressed: now == null ? null : actions.toggleHere,
          ),
          // It teaches once: the first pin takes it away.
          if (first && !context.isMobile)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: context.spacing.space1),
                child: Row(
                  spacing: context.spacing.space2,
                  children: [
                    Flexible(
                      child: Text(
                        "Pin a page or drag one here, then reach it with",
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: Theme.of(context).textTheme.labelMedium!
                            .copyWith(color: context.colors.contentHelper),
                      ),
                    ),
                    const PlaceKey(index: 0),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
