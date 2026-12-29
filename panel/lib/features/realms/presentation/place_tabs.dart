import "package:typewriter_panel/typewriter_panel.dart";

/// Every place a person opened as a tab, in the order they opened them. The one
/// they left longest ago makes room for a new one.
class PlaceTabs extends HookConsumerWidget {
  const PlaceTabs({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rail = useMemoized(GlobalKey<PlaceRailState>.new);
    final tabs = ref.watch(keptPlacesProvider(scope, PlaceShelf.tabs));
    final now = ref.watch(placeNowProvider(scope));
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    final open = now?.open;
    useEffect(() {
      if (open == null) return null;
      // Providers may not change while the page builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final all = ref.read(keptPlacesProvider(scope, PlaceShelf.tabs));
        if (all.any((it) => it?.place.open == open)) return;
        PlaceActions(
          context,
          ref,
          scope,
          PlaceShelf.tabs,
        ).keep(RealmPlace(open: open));
      });
      return null;
    }, [scope, open]);
    if (document == null) return SizedBox(height: PlaceChip.heightOf(context));
    final actions = PlaceActions(context, ref, scope, PlaceShelf.tabs);
    final places = [for (final tab in tabs.nonNulls) tab.place];
    final here =
        places.firstWhereOrNull((it) => it == now) ??
        places.firstWhereOrNull((it) => it.holds(now));

    return PlaceDropArea<int>(
      scope: scope,
      aimAt: (at) => switch (rail.currentState?.itemAt(at)) {
        final RealmPlace place => places.indexOf(place),
        _ => places.length,
      },
      onPlace: (place, index) => actions.keep(place, at: index),
      builder: (context, aim) => GlidingSelection(
        child: PlaceRail(
          key: rail,
          height: PlaceChip.heightOf(context),
          current: here,
          items: [
            for (final (index, tab) in tabs.nonNulls.indexed)
              _tab(
                context,
                actions,
                tab,
                PlaceLook.of(document, tab.place, name: tab.name),
                index,
                current: tab.place == here,
                aimed: aim == index,
                alone: tabs.length == 1,
              ),
            if (aim == places.length)
              RailItem(
                key: "drop",
                wanted: 72,
                least: PlaceChip.heightOf(context),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colors.contentBrand.withValues(alpha: 0.22),
                    borderRadius: context.shapes.mediumBorderRadius,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  RailItem _tab(
    BuildContext context,
    PlaceActions actions,
    KeptPlace tab,
    PlaceLook look,
    int index, {
    required bool current,
    required bool aimed,
    required bool alone,
  }) {
    final widths = PlaceChip.widthsOf(context, look, index, after: true);
    void close() => actions.close(index);
    return RailItem(
      key: tab.place,
      wanted: widths.wanted,
      least: widths.least,
      child: PlaceChip(
        kept: tab,
        look: look,
        index: index,
        current: current,
        aimed: aimed,
        onPressed: () => actions.hop(index),
        menu: [
          MenuItem(
            label: "Close",
            icon: const Icon(Icons.close_rounded),
            onPressed: alone ? null : close,
          ),
          MenuItem(
            label: "Close all others",
            icon: const Icon(Icons.clear_all_rounded),
            onPressed: alone
                ? null
                : () {
                    for (var other = KeptPlaces.most; other >= 0; other--) {
                      if (other != index) actions.takeOut(other);
                    }
                  },
          ),
        ],
        after: alone
            ? null
            : Pressable(
                label: "Close ${look.name}",
                tooltip: "Close",
                command: current ? PlaceCommands.pin : null,
                radius: context.shapes.small,
                onPressed: close,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: context.colors.contentSecondary,
                  ),
                ),
              ),
      ),
    );
  }
}
