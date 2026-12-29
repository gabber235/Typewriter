import "package:typewriter_panel/typewriter_panel.dart";

/// Shows every pinned place at once, and goes to the one a person chooses.
Future<void> showPlaceBoard(BuildContext context, AuthoringScope scope) =>
    showAdvancedDialog<void>(
      context: context,
      builder: (context) => Center(child: PlaceBoard(scope: scope)),
    );

/// Opens the board, and pins what is dropped on it.
class PlaceBoardButton extends ConsumerWidget {
  const PlaceBoardButton({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = PlaceActions(context, ref, scope, PlaceShelf.pinned);
    final held = ref.watch(resourceInHandProvider) != null;
    return PlaceDropArea<bool>(
      scope: scope,
      aimAt: (_) => true,
      onPlace: (place, _) => actions.keep(place),
      builder: (context, aim) => AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: context.shapes.mediumBorderRadius,
          color: context.colors.contentBrand.withValues(
            alpha: aim ?? false
                ? 0.28
                : held
                ? 0.12
                : 0,
          ),
        ),
        child: ChangingSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Button.icon(
                label: "Pinned places",
                command: PlaceCommands.board,
                size: ButtonSize.small,
                icon: const Icon(Icons.grid_view_rounded),
                onPressed: () => unawaited(actions.showBoard()),
              ),
              if (held)
                Padding(
                  padding: EdgeInsets.only(right: context.spacing.space3),
                  child: Text(
                    "Drop to pin",
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The nine numbers as on a number pad read from the top. A pinned place shows
/// what it looks like, and a free number takes the place a person is at.
class PlaceBoard extends HookConsumerWidget {
  const PlaceBoard({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(keptPlacesProvider(scope, PlaceShelf.pinned));
    final now = ref.watch(placeNowProvider(scope));
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null) return const SizedBox.shrink();
    final actions = PlaceActions(context, ref, scope, PlaceShelf.pinned);
    void close() => Navigator.of(context).pop();
    final gap = context.spacing.space2;
    final first = max(0, kept.indexWhere((it) => it?.place == now));

    return RegisteredActionShortcuts(
      shortcuts: [
        ...placeNumbers(ref, actions, before: close),
        ActionShortcut(
          command: PlaceCommands.pin,
          priority: 0,
          onInvoke: (_) => actions.toggleHere(),
        ),
        for (final command in [PlaceCommands.board, NavigationCommands.dismiss])
          ActionShortcut(
            command: command,
            priority: 0,
            onInvoke: (_) => close(),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space4),
          child: MenuSurface(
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
  });

  final int index;
  final KeptPlace? kept;
  final RealmPlace? now;
  final AuthoringDocument document;
  final PlaceActions actions;
  final bool autofocus;
  final VoidCallback onLeave;

  /// The room of the sketch, above that of the name.
  static const _sketch = 72.0;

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
    final cell = Pressable(
      focusNode: focus,
      radius: context.shapes.large,
      selected: kept == null ? null : here,
      fill: here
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
          : () => actions.keepHere(at: index),
      child: face,
    );
    final target = PlaceDropArea<bool>(
      scope: actions.scope,
      aimAt: (_) => true,
      onPlace: (place, _) => actions.keep(place, at: index),
      builder: (context, aim) => AnimatedOpacity(
        opacity: aim ?? false ? 0.6 : 1,
        duration: const Duration(milliseconds: 120),
        child: cell,
      ),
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
      child: context.isMobile
          ? target
          : PlaceDragSource(kept: kept, look: look, child: target),
    );
  }
}

/// A place from afar: where its cards stand and in which colors, which is how a
/// person remembers it. A place without a canvas shows [otherwise].
class PlaceSketch extends StatelessWidget {
  const PlaceSketch({
    required this.document,
    required this.place,
    required this.otherwise,
    super.key,
  });

  final AuthoringDocument document;
  final RealmPlace place;
  final Widget otherwise;

  @override
  Widget build(BuildContext context) {
    final catalog = document.catalog;
    final cards = <({Rect at, Color? color, bool chosen})>[
      for (final id in document.relations.ownedBy(place.open))
        if (document.resource(id) case final record?)
          if (record.graphRect(catalog) case final rect?)
            (
              at: Rect.fromLTWH(
                rect.x.toDouble(),
                rect.y.toDouble(),
                rect.width.toDouble(),
                rect.height.toDouble(),
              ),
              color: catalog.appearanceOf(record).accentColor,
              chosen: place.selected.contains(id),
            ),
    ];
    if (cards.isEmpty) {
      return ExcludeSemantics(child: Center(child: otherwise));
    }
    return ExcludeSemantics(
      child: CustomPaint(
        painter: _SketchPainter(
          cards: cards,
          plain: context.colors.contentSecondary,
          chosen: context.colors.focusRing,
        ),
      ),
    );
  }
}

class _SketchPainter extends CustomPainter {
  _SketchPainter({
    required this.cards,
    required this.plain,
    required this.chosen,
  });

  final List<({Rect at, Color? color, bool chosen})> cards;
  final Color plain;
  final Color chosen;

  @override
  void paint(Canvas canvas, Size size) {
    final area = (Offset.zero & size).deflate(4);
    final all = cards.map((it) => it.at).reduce((a, b) => a.expandToInclude(b));
    final scale = min(
      7.0,
      min(area.width / all.width, area.height / all.height),
    );
    final start = area.center - all.center * scale;
    canvas.clipRect(Offset.zero & size);
    for (final card in cards) {
      final at = Rect.fromLTWH(
        start.dx + card.at.left * scale,
        start.dy + card.at.top * scale,
        max(2, card.at.width * scale - 1),
        max(2, card.at.height * scale - 1),
      );
      final shape = RRect.fromRectAndRadius(at, const Radius.circular(2));
      canvas.drawRRect(
        shape,
        Paint()
          ..color = (card.color ?? plain).withValues(
            alpha: card.chosen ? 1 : 0.6,
          ),
      );
      if (card.chosen) {
        canvas.drawRRect(
          shape.inflate(2),
          Paint()
            ..color = chosen
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SketchPainter old) => !listEquals(cards, old.cards);
}
