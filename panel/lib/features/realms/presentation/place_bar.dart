import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "place_bar.g.dart";

/// Whether the bar at [context] is the one a person sees. A page they went on
/// from keeps its own, below the page that is open.
bool _answers(
  BuildContext context,
  WidgetRef ref,
  AuthoringScope scope,
  skir.ResourceId resource,
) =>
    (ModalRoute.of(context)?.isCurrent ?? true) &&
    ref.read(routedResourceProvider(scope)) == resource;

/// Counts how often a person asked for what they opened last with the
/// keyboard. The bar of the open place answers with its menu.
@riverpod
class RecentAsked extends _$RecentAsked {
  @override
  int build(AuthoringScope scope) => 0;

  void ask() => state++;
}

/// The number a person last asked to pin at with the keyboard. The bar of the
/// open place answers, so that it tells about it at the place itself.
@riverpod
class PinAsked extends _$PinAsked {
  @override
  ({int index})? build(AuthoringScope scope) => null;

  void ask(int index) => state = (index: index);

  @override
  bool updateShouldNotify(({int index})? previous, ({int index})? next) => true;
}

/// How many columns the open row has under what is dragged. The page that opens
/// then may be narrower, and a number must not go elsewhere under the pointer.
@riverpod
class SpotColumns extends _$SpotColumns {
  @override
  int? build(AuthoringScope scope) {
    // The bar of the next page asks before the one of this page is gone.
    ref.keepAlive();
    ref.listen(resourceInHandProvider, (_, drag) {
      if (drag == null) state = null;
    });
    return null;
  }

  void keep(SpotsLayout layout) => state = layout.columns;
}

/// The bar above a page: the way a person came and the places they keep at
/// hand.
///
/// It opens and shows every number while something is dragged over it, and when
/// a person asks for a number with the pin. It lies over the page then, so
/// nothing below it moves. A pinned place opens when something is held still
/// over it, and the drag goes on there.
class PlaceBar extends HookConsumerWidget {
  const PlaceBar({required this.scope, required this.resource, super.key});

  final AuthoringScope scope;
  final skir.ResourceId resource;

  /// A drag from the bar to its open spots is over neither for a moment.
  static const _stay = Duration(milliseconds: 90);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rail = useMemoized(GlobalKey<PlaceRailState>.new);
    final bar = useGlobalKey();
    final portal = useMemoized(OverlayPortalController.new);
    final pinButton = useFocusNode();
    final opening = useAnimationController(
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 200),
    );
    final curve = useMemoized(
      () => CurvedAnimation(
        parent: opening,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
      [opening],
    );
    useEffect(() => curve.dispose, [curve]);
    final asking = useState(false);
    final held = useState<HeldPlace<int>?>(null);
    final columns = useRef<int?>(null);
    final turned = useState<int?>(null);
    final leaving = useRef<Timer?>(null);
    useEffect(
      () =>
          () => leaving.value?.cancel(),
      const [],
    );
    final ticker = useSingleTickerProvider();
    // The bar stays when a person goes to another Realm.
    final openAt = useRef<ValueChanged<int>?>(null)
      ..value = (index) {
        final place = ref
            .read(keptPlacesProvider(scope))
            .elementAtOrNull(index)
            ?.place;
        if (place == null) return;
        unawaited(
          ref.read(placeTravelProvider(scope).notifier).go(place)
          // The bar of the place that opened has the drag now.
          .whenComplete(() {
            if (context.mounted) held.value = null;
          }),
        );
      };
    final waits = useMemoized(
      () => HeldStill<int>(
        vsync: ticker,
        onFull: (index) => openAt.value?.call(index),
      ),
    );
    useEffect(() => waits.dispose, [waits]);
    // The spots draw how far it is. Only whether it shows is for this.
    useListenableSelector(waits.filling, () => waits.filling.isDismissed);
    final due = useValueListenable(waits.due);
    // The place that opened below a hand that held still over its number. The
    // hand is still there, and lets go of nothing else.
    final opened = useState<int?>(null);
    final still = MediaQuery.disableAnimationsOf(context);
    final open = asking.value || held.value != null;
    useEffect(() {
      // Showing a portal rebuilds the overlay, which may not happen mid build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (open) {
          portal.show();
          still ? opening.value = 1 : unawaited(opening.forward());
        } else if (portal.isShowing) {
          if (still) opening.value = 0;
          opening.reverse().whenComplete(() {
            if (!context.mounted || !opening.isDismissed) return;
            portal.hide();
            columns.value = null;
          });
        }
      });
      return null;
    }, [open]);

    final kept = ref.watch(keptPlacesProvider(scope));
    final now = ref.watch(placeNowProvider(scope));
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    final actions = PlaceActions(
      context,
      ref,
      scope,
      shownAt: (place) =>
          rail.currentState?.contextOf(place) ?? bar.currentContext,
    );
    ref.listen(pinAskedProvider(scope), (_, asked) {
      if (asked != null && _answers(context, ref, scope, resource)) {
        actions.pinHere(asked.index);
      }
    });
    final room = PageRoom.of(context);
    final around = EdgeInsets.fromLTRB(
      context.spacing.space1,
      context.spacing.space1,
      context.spacing.space2,
      context.spacing.space1,
    );

    SpotsLayout layoutOf(RenderBox box) => SpotsLayout.of(
      context,
      min(box.size.width - around.left * 2, SpotsLayout.widest),
      columns: columns.value,
    );
    int? spotAt(Offset global) =>
        switch (bar.currentContext?.findRenderObject()) {
          final RenderBox box => layoutOf(box).indexAt(
            box.globalToLocal(global) - Offset(around.left, around.top),
          ),
          _ => null,
        };

    /// Whether the place at [index] is somewhere else a person can go with
    /// what they hold.
    bool opens(int? index) {
      final place = index == null ? null : kept.elementAtOrNull(index)?.place;
      return place != null &&
          document != null &&
          place.existsIn(document) &&
          place.open != ref.read(routedResourceProvider(scope));
    }

    void hold(HeldPlace<int>? over) {
      leaving.value?.cancel();
      if (over == null) {
        waits.over(null);
        leaving.value = Timer(_stay, () => held.value = opened.value = null);
        return;
      }
      if (over.aim != opened.value) opened.value = null;
      if (held.value == null && over.carried) {
        if (bar.currentContext?.findRenderObject() case final RenderBox box) {
          final layout = layoutOf(box);
          columns.value = layout.columns;
          ref.read(spotColumnsProvider(scope).notifier).keep(layout);
        }
      }
      held.value = over;
      final aim = over.aim;
      waits.over(over.carried && opens(aim) ? aim : null, over.at);
    }

    // A drag that came along from another page is over the row already, where
    // it was open a moment ago.
    useEffect(() {
      final drag = ref.read(resourceInHandProvider);
      if (drag == null) return null;
      void check() {
        final box = bar.currentContext?.findRenderObject();
        final at = drag.pointer;
        if (!context.mounted || box is! RenderBox) return;
        final room =
            box.localToGlobal(Offset.zero) &
            Size(box.size.width, layoutOf(box).size.height + around.vertical);
        final now = ref.read(workingAuthoringDocumentProvider(scope)).value;
        final place = now == null
            ? null
            : RealmPlace.of(now, drag.value.primary.resourceId);
        if (place != null && drag.canHover && at != null && room.contains(at)) {
          if (held.value != null) return;
          opening.value = 1;
          columns.value = ref.read(spotColumnsProvider(scope));
          final aim = spotAt(at);
          if (aim != null &&
              ref
                      .read(keptPlacesProvider(scope))
                      .elementAtOrNull(aim)
                      ?.place
                      .open ==
                  resource) {
            opened.value = aim;
          }
          held.value = HeldPlace(place: place, aim: aim, at: at, carried: true);
          return;
        }
        drag.at.removeListener(check);
        drag.removeListener(check);
        if (held.value != null) hold(null);
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        drag.at.addListener(check);
        drag.addListener(check);
        check();
      });
      return () {
        drag.at.removeListener(check);
        drag.removeListener(check);
      };
    }, const []);

    void stopAsking() {
      if (!asking.value) return;
      asking.value = false;
      turned.value = null;
      pinButton.requestFocus();
    }

    void choose(int index) {
      actions.pinHere(index);
      stopAsking();
    }

    // Does what the card in the hand says it does.
    void letGo(RealmPlace place, int at) {
      if (opened.value == at) return;
      if (waits.due.value != at) return actions.pin(place, at);
      // Full means that it opens already.
      if (!waits.filling.isCompleted) openAt.value?.call(at);
    }

    Widget area(Widget child, {String? says}) => PlaceDropArea<int>(
      scope: scope,
      aimAt: spotAt,
      onHeld: hold,
      onPlace: letGo,
      says: says,
      builder: (context, _) => child,
    );

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: portal,
      overlayChildBuilder: (context, layout) {
        final box = bar.currentContext?.findRenderObject();
        if (document == null || box is! RenderBox || !box.hasSize) {
          return const SizedBox.shrink();
        }
        final spots = layoutOf(box);
        final incoming = held.value?.place ?? now;
        final asks = asking.value && held.value == null;
        ({String? does, String says})? wordsAt(int index) {
          if (incoming == null) return null;
          final name = switch (kept.elementAtOrNull(index)) {
            null => null,
            final one => PlaceLook.of(document, one.place, name: one.name).name,
          };
          if (!asks && due == index) return (does: "Open", says: "Open $name");
          if (!asks && opened.value == index) {
            return (does: null, says: "$name is open");
          }
          final change = actions.changeOf(incoming, index);
          if (asks && change == PinChange.stays) {
            return (does: "Unpin", says: "Unpin ${index + 1}");
          }
          return (does: change.short, says: change.at(index));
        }

        final origin = MatrixUtils.transformPoint(
          layout.childPaintTransform,
          Offset(around.left, room.top + around.top),
        );
        final here = PlaceTray.currentOf(kept, now);
        final free = Iterable<int>.generate(KeptPlaces.most)
            .firstWhereOrNull((it) => kept.elementAtOrNull(it) == null);
        final panel = PlaceSpots(
          layout: spots,
          opening: curve,
          closedHeight: PlaceChip.heightOf(context),
          incoming: incoming == null ? null : PlaceLook.of(document, incoming),
          aim: held.value == null ? turned.value : held.value?.aim,
          opens: switch (waits.target) {
            final at? => (at: at, filling: waits.filling),
            null => null,
          },
          onPressed: asks ? choose : null,
          onTurned: (index) => turned.value = index,
          first: free ?? 0,
          spots: [
            for (var index = 0; index < KeptPlaces.most; index++)
              switch (kept.elementAtOrNull(index)) {
                null => PlaceSpot(says: wordsAt(index)?.says),
                final one => PlaceSpot(
                  look: PlaceLook.of(document, one.place, name: one.name),
                  here: one.place == here,
                  from: switch (rail.currentState?.rectOf(one.place)) {
                    final at? => at.shift(
                      -box.localToGlobal(Offset(around.left, around.top)),
                    ),
                    null => null,
                  },
                  does: wordsAt(index)?.does,
                  says: wordsAt(index)?.says,
                ),
              },
          ],
        );
        final aimed = held.value?.aim;
        final says = aimed == null ? null : wordsAt(aimed)?.says;
        final name = aimed == null ? null : panel.spots[aimed].look?.name;
        // The pin has its own name, as far as there is room for it.
        final tells =
            says != null &&
                name != null &&
                !says.contains(name) &&
                spots.cuts(context, name)
            ? "$says, $name"
            : says;
        return Stack(
          children: [
            Positioned(
              left: origin.dx,
              top: origin.dy,
              child: !asking.value
                  ? area(panel, says: tells)
                  : RegisteredActionShortcuts(
                      shortcuts: [
                        ActionShortcut(
                          command: NavigationCommands.dismiss,
                          priority: 0,
                          onInvoke: (_) => stopAsking(),
                        ),
                        for (final (index, command)
                            in PlaceCommands.numbers.indexed)
                          ActionShortcut(
                            command: command,
                            priority: 0,
                            onInvoke: (_) => choose(index),
                          ),
                        ...placePins(choose),
                      ],
                      child: TapRegion(
                        groupId: portal,
                        onTapOutside: (_) {
                          asking.value = false;
                          turned.value = null;
                        },
                        child: panel,
                      ),
                    ),
            ),
          ],
        );
      },
      child: Padding(
        padding: room.copyWith(bottom: 0),
        child: area(
          Padding(
            key: bar,
            padding: around,
            child: Row(
              children: [
                PlaceWay(scope: scope, resource: resource),
                SizedBox(width: context.spacing.space2),
                Expanded(
                  child: TapRegion(
                    groupId: portal,
                    child: AnimatedBuilder(
                      animation: opening,
                      builder: (context, child) => Opacity(
                        // The spots stand for them meanwhile.
                        opacity: opening.isDismissed ? 1 : 0,
                        child: child,
                      ),
                      child: PlaceTray(
                        scope: scope,
                        actions: actions,
                        rail: rail,
                        pinButton: pinButton,
                        asking: asking.value,
                        onAsk: () => asking.value = !asking.value,
                      ),
                    ),
                  ),
                ),
                PlaceExtras(scope: scope, resource: resource),
              ],
            ),
          ),
        ),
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
    final actions = PlaceActions(context, ref, scope);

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
      if (_answers(context, ref, scope, resource)) unawaited(showRecent());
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
    final about = issues?.about(resource) ?? const <ResourceIssue>[];
    final checking = issues?.checking ?? true;
    final unavailable = issues?.unavailable ?? false;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space2,
      children: [
        if (about.isNotEmpty || checking || unavailable)
          ResourceIssueBadge(
            issues: about,
            checking: checking,
            unavailable: unavailable,
          ),
        for (final creation in creations.skip(1))
          Button(
            label: creation.label,
            size: ButtonSize.small,
            icon: const Icon(Icons.add_rounded),
            onPressed: () =>
                ref.createSelectedResource(context: context, aim: creation.aim),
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
      emptyMessage: "What you open shows up here",
      width: 360,
      sections: [ChoiceMenuSection(entries: entries)],
    );
  }
}
