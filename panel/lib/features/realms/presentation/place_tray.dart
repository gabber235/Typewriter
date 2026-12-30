import "package:typewriter_panel/typewriter_panel.dart";

/// The pinned places in a row, each with the number a person gave it. Its end
/// pins where they are and shows all places at once.
class PlaceTray extends ConsumerWidget {
  const PlaceTray({
    required this.scope,
    required this.actions,
    required this.rail,
    required this.pinButton,
    required this.asking,
    required this.onAsk,
    super.key,
  });

  final AuthoringScope scope;
  final PlaceActions actions;
  final GlobalKey<PlaceRailState> rail;
  final FocusNode pinButton;

  /// Whether the row shows its spots to choose a number.
  final bool asking;
  final VoidCallback onAsk;

  /// The pin a person is at: the one with what they selected before the one of
  /// the page around it.
  static RealmPlace? currentOf(List<KeptPlace?> kept, RealmPlace? now) {
    final places = kept.nonNulls.map((it) => it.place);
    return places.firstWhereOrNull((it) => it == now) ??
        places.firstWhereOrNull((it) => it.holds(now));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(keptPlacesProvider(scope));
    final now = ref.watch(placeNowProvider(scope));
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null) return SizedBox(height: PlaceChip.heightOf(context));
    final here = currentOf(kept, now);
    return GlidingSelection(
      child: PlaceRail(
        key: rail,
        height: PlaceChip.heightOf(context),
        current: here,
        items: [
          for (final (index, one) in kept.indexed)
            if (one != null) _chip(context, document, one, index, here),
        ],
        end: _end(
          context,
          first: kept.isEmpty,
          pinned: kept.any((it) => it?.place == now),
          enabled: now != null,
        ),
      ),
    );
  }

  RailItem _chip(
    BuildContext context,
    AuthoringDocument document,
    KeptPlace one,
    int index,
    RealmPlace? here,
  ) {
    final look = PlaceLook.of(document, one.place, name: one.name);
    return RailItem(
      key: one.place,
      width: PlaceChip.widthOf(context, look, index),
      child: PlaceChip(
        kept: one,
        look: look,
        index: index,
        current: one.place == here,
        onPressed: () => actions.hop(index),
        menu: [
          MenuItem(
            label: "Move left",
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: index == 0 || look.gone
                ? null
                : () => actions.pin(one.place, index - 1),
          ),
          MenuItem(
            label: "Move right",
            icon: const Icon(Icons.arrow_forward_rounded),
            onPressed: index == KeptPlaces.most - 1 || look.gone
                ? null
                : () => actions.pin(one.place, index + 1),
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

  RailItem _end(
    BuildContext context, {
    required bool first,
    required bool pinned,
    required bool enabled,
  }) {
    // A finger gets a button of this size.
    final button = max(44.0, PlaceChip.heightOf(context) * 1.25);
    // It teaches once: the first pin takes it away.
    final teaches = first && !context.isMobile;
    return RailItem(
      key: "end",
      width: button * 2 + (teaches ? 380 : 0),
      child: Row(
        children: [
          Button.icon(
            label: "Pin this place",
            focusNode: pinButton,
            size: ButtonSize.small,
            icon: Icon(
              pinned || asking
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
            ),
            onPressed: enabled ? onAsk : null,
          ),
          Button.icon(
            label: "Pinned places",
            command: PlaceCommands.board,
            size: ButtonSize.small,
            icon: const Icon(Icons.grid_view_rounded),
            onPressed: () => unawaited(actions.showBoard()),
          ),
          if (teaches)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: context.spacing.space1),
                child: Row(
                  spacing: context.spacing.space2,
                  children: [
                    Flexible(
                      child: Text(
                        "Drag what you often need here, or pin this with",
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: Theme.of(context).textTheme.labelMedium!
                            .copyWith(color: context.colors.contentHelper),
                      ),
                    ),
                    CommandKeysDisplay(
                      PlaceCommands.pins.first,
                      size: 11,
                      style: KeyStyle.outline(
                        foregroundColor: context.colors.contentSecondary,
                        borderColor: context.colors.contentSecondary.withValues(
                          alpha: 0.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
