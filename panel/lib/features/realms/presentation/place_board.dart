import "package:typewriter_panel/typewriter_panel.dart";

/// Shows every pinned place at once, and goes to the one a person chooses.
Future<void> showPlaceBoard(BuildContext context, AuthoringScope scope) =>
    showAdvancedDialog<void>(
      context: context,
      builder: (context) => Center(child: PlaceBoard(scope: scope)),
    );

/// The nine numbers as on a number pad read from the top. A pinned place shows
/// what it looks like, and a free number takes the place a person is at.
///
/// A place can be dragged to another number. Taken off the board it is the
/// thing itself: the board goes, and it can be dropped wherever that can.
class PlaceBoard extends HookConsumerWidget {
  const PlaceBoard({required this.scope, super.key});

  final AuthoringScope scope;

  /// So far beside the board a hand still means the board.
  static const _around = 20.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surface = useGlobalKey();
    final taken = useState<int?>(null);
    final drag = ref.watch(resourceInHandProvider);
    final route = ModalRoute.of(context);
    final away = route is GrowingRoute && route.isAway;
    ref.listen(resourceInHandProvider, (_, drag) {
      if (drag != null || route is! GrowingRoute || !route.isAway) return;
      route.close();
    });
    useEffect(() {
      if (drag == null) return null;
      void leave() {
        final box = surface.currentContext?.findRenderObject();
        final at = drag.pointer;
        if (at == null || box is! RenderBox || !box.attached) return;
        final board = box.localToGlobal(Offset.zero) & box.size;
        if (board.inflate(_around).contains(at)) return;
        if (route is GrowingRoute) route.stepAway();
      }

      drag.at.addListener(leave);
      return () => drag.at.removeListener(leave);
    }, [drag, route]);
    final kept = ref.watch(keptPlacesProvider(scope));
    final now = ref.watch(placeNowProvider(scope));
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null) return const SizedBox.shrink();
    final actions = PlaceActions(context, ref, scope);
    void close() => Navigator.of(context).pop();
    final gap = context.spacing.space2;
    final first = max(0, kept.indexWhere((it) => it?.place == now));

    return RegisteredActionShortcuts(
      shortcuts: [
        if (!away) ...[
          ...placeNumbers(ref, actions, before: close),
          ...placePins(actions.pinHere),
          for (final command in [
            PlaceCommands.board,
            NavigationCommands.dismiss,
          ])
            ActionShortcut(
              command: command,
              priority: 0,
              onInvoke: (_) => close(),
            ),
        ],
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space4),
          child: MenuSurface(
            key: surface,
            child: Padding(
              padding: EdgeInsets.all(context.spacing.space3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: gap,
                children: [
                  for (var row = 0; row < 3; row++)
                    Row(
                      spacing: gap,
                      children: [
                        for (var index = row * 3; index < row * 3 + 3; index++)
                          Expanded(
                            child: _Cell(
                              index: index,
                              kept: kept.elementAtOrNull(index),
                              now: now,
                              document: document,
                              actions: actions,
                              autofocus: index == first,
                              onLeave: close,
                              onTaken: () => taken.value = index,
                              says: switch (taken.value) {
                                final from? => switch (kept.elementAtOrNull(
                                  from,
                                )) {
                                  final one? =>
                                    actions
                                        .changeOf(one.place, index)
                                        .at(index),
                                  null => null,
                                },
                                null => null,
                              },
                              onPlace: (place) =>
                                  actions.pin(switch (taken.value) {
                                    final from? => kept[from]?.place ?? place,
                                    null => place,
                                  }, index),
                            ),
                          ),
                      ],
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

class _Cell extends HookWidget {
  const _Cell({
    required this.index,
    required this.kept,
    required this.now,
    required this.document,
    required this.actions,
    required this.autofocus,
    required this.onLeave,
    required this.onTaken,
    required this.onPlace,
    required this.says,
  });

  final int index;
  final KeptPlace? kept;
  final RealmPlace? now;
  final AuthoringDocument document;
  final PlaceActions actions;
  final bool autofocus;
  final VoidCallback onLeave;

  /// A person took hold of it.
  final VoidCallback onTaken;

  /// What dropping it here does.
  final String? says;

  /// Another place is dropped here.
  final ValueChanged<RealmPlace> onPlace;

  /// The room of the sketch, above that of the name.
  static const _sketch = 96.0;

  @override
  Widget build(BuildContext context) {
    final focus = useFocusNode();
    useEffect(() {
      if (autofocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) focus.requestFocus();
        });
      }
      return null;
    }, const []);
    final kept = this.kept;
    final now = this.now;
    final look = kept == null
        ? null
        : PlaceLook.of(document, kept.place, name: kept.name);
    final here = kept != null && kept.place.holds(now);
    final style = Theme.of(context).textTheme;
    // There are no keys to show on a phone, and a name needs all the room.
    final phone = context.isMobile;
    final words = MediaQuery.textScalerOf(context).scale(36) + 8;
    final face = SizedBox(
      height: _sketch + words,
      child: Stack(
        children: [
          if (kept != null && look != null && !look.gone)
            Positioned.fill(
              top: 8,
              left: phone ? 12 : 34,
              right: 12,
              bottom: words + 4,
              child: PlaceSketch(
                document: document,
                place: kept.place,
                otherwise: ResourceIcon(
                  icon: look.icon,
                  color: look.color,
                  size: 36,
                ),
              ),
            ),
          if (!phone)
            Positioned(
              top: 8,
              left: 8,
              child: PlaceKey(index: index, lit: here),
            ),
          if (look != null)
            Positioned(
              left: 10,
              right: 10,
              bottom: 8,
              child: Row(
                spacing: context.spacing.space2,
                children: [
                  if (!phone)
                    if (look.gone)
                      Icon(
                        Icons.link_off_rounded,
                        size: 18,
                        color: context.colors.contentDisabled,
                      )
                    else
                      ResourceIcon(
                        icon: look.icon,
                        color: look.color,
                        size: 18,
                      ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          look.name,
                          maxLines: phone && !look.gone ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.labelLarge!.copyWith(
                            decoration: look.gone
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        if (look.gone || look.inside != null && !phone)
                          Text(
                            look.gone ? "Deleted" : look.inside!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.labelSmall!.copyWith(
                              color: context.colors.contentSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else if (now != null)
            Center(
              child: Icon(
                Icons.push_pin_outlined,
                size: 20,
                color: context.colors.contentDisabled,
              ),
            ),
        ],
      ),
    );
    Widget cell({required bool aimed}) => Pressable(
      focusNode: focus,
      radius: context.shapes.large,
      selected: kept == null ? null : here,
      fill: aimed
          ? context.colors.contentBrand.withValues(alpha: 0.24)
          : here
          ? GlidingSelection.colorOf(context)
          : context.colors.contentPrimary.withValues(
              alpha: kept == null ? 0.02 : 0.05,
            ),
      label: look?.full,
      tooltip: kept != null || now == null
          ? null
          : "Pin ${PlaceLook.of(document, now).name} here",
      onPressed: kept != null
          ? () {
              onLeave();
              actions.hop(index);
            }
          : now == null
          ? null
          : () => actions.pinHere(index),
      child: face,
    );
    final target = PlaceDropArea<bool>(
      scope: actions.scope,
      aimAt: (_) => true,
      onPlace: (place, _) => onPlace(place),
      says: says,
      builder: (context, aim) => cell(aimed: aim ?? false),
    );
    if (kept == null || look == null) return target;
    return ContextMenuRegion(
      items: [
        MenuItem(
          label: "Unpin",
          icon: const Icon(Icons.push_pin_outlined),
          onPressed: () => actions.takeOut(index),
        ),
      ],
      child: look.gone || phone
          ? target
          : Listener(
              onPointerDown: (_) => onTaken(),
              child: ResourceDragSource(
                drag: ResourceDrag(
                  scope: actions.scope,
                  primary: AuthoringResourceIdentifier.inScope(
                    actions.scope,
                    kept.place.about,
                  ),
                  subjects: [kept.place.about],
                ),
                enabled: true,
                child: target,
              ),
            ),
    );
  }
}
