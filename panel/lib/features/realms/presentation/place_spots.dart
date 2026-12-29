import "package:typewriter_panel/typewriter_panel.dart";

/// Where each spot stands in a width of [width]: all in one row, or in fewer
/// columns when there is too little room to read a name.
@immutable
class SpotsLayout {
  const SpotsLayout._(this.width, this.columns, this.spot);

  /// Takes [columns] as they are when the row is open already.
  factory SpotsLayout.of(BuildContext context, double width, {int? columns}) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    double wide(int columns) =>
        (width - pad * 2 - gap * (columns - 1)) / columns;
    final across =
        columns ??
        const [
          KeptPlaces.most,
          5,
          3,
        ].firstWhere((columns) => columns == 3 || wide(columns) >= 84 * scale);
    return SpotsLayout._(
      width,
      across,
      Size(max(1, wide(across)), 36 * scale + 16),
    );
  }

  static const pad = 6.0;
  static const gap = 4.0;

  /// Wider spots than this are further apart than a hand likes.
  static const widest = 1120.0;

  final double width;
  final int columns;
  final Size spot;

  Size get size {
    final rows = (KeptPlaces.most / columns).ceil();
    return Size(width, pad * 2 + rows * spot.height + gap * (rows - 1));
  }

  Rect rectOf(int index) =>
      Offset(
        pad + (index % columns) * (spot.width + gap),
        pad + (index ~/ columns) * (spot.height + gap),
      ) &
      spot;

  /// Whether [name] is too long to read in a spot.
  bool cuts(BuildContext context, String name) =>
      PlaceChip.nameWidthOf(context, name) > spot.width - PlaceChip.side - 5;

  /// The spot nearest to [at].
  int indexAt(Offset at) =>
      Iterable<int>.generate(KeptPlaces.most).reduce((nearest, index) {
        double away(int index) {
          final spot = rectOf(index);
          return Offset(
            max(0, max(spot.left - at.dx, at.dx - spot.right)),
            max(0, max(spot.top - at.dy, at.dy - spot.bottom)),
          ).distanceSquared;
        }

        return away(index) < away(nearest) ? index : nearest;
      });
}

/// One number of [PlaceSpots] with what stands there.
@immutable
class PlaceSpot {
  const PlaceSpot({
    this.look,
    this.from,
    this.here = false,
    this.does,
    this.says,
  });

  /// Null while the number is free.
  final PlaceLook? look;

  /// Where its chip is while the spots are closed, or null when none shows.
  final Rect? from;

  /// Whether the person is at the place.
  final bool here;

  /// What happens to the place that stands here, such as "Replace".
  final String? does;

  /// All that choosing this number does, for a screen reader.
  final String? says;
}

/// Every number with what is pinned there, free or taken. A pinned place comes
/// from its chip in the row and goes back to it, so the row itself seems to
/// open.
class PlaceSpots extends StatelessWidget {
  const PlaceSpots({
    required this.layout,
    required this.spots,
    required this.opening,
    required this.closedHeight,
    required this.incoming,
    this.aim,
    this.opens,
    this.onPressed,
    this.onTurned,
    this.first,
    super.key,
  });

  final SpotsLayout layout;
  final List<PlaceSpot> spots;
  final Animation<double> opening;
  final double closedHeight;

  /// What a spot gets when a person chooses it.
  final PlaceLook? incoming;

  /// The spot a person points at.
  final int? aim;

  /// The spot that opens once it is [HeldStill.filling] all the way.
  final ({int at, Animation<double> filling})? opens;

  /// Lets a person choose a spot by pressing it. Null while they drag.
  final ValueChanged<int>? onPressed;

  /// Tells which spot the pointer or the keyboard is on.
  final ValueChanged<int?>? onTurned;

  /// The spot the keyboard starts on.
  final int? first;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: opening,
    builder: (context, _) {
      final open = opening.value;
      return SizedBox(
        width: layout.width,
        height: lerpDouble(closedHeight, layout.size.height, open),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: Opacity(
                opacity: min(1, open * 1.6),
                child: const MenuSurface(child: SizedBox.expand()),
              ),
            ),
            Positioned.fill(
              child: ClipRect(
                child: FocusTraversalGroup(
                  policy: ReadingOrderTraversalPolicy(
                    requestFocusCallback: FollowsFocus.onlyFocus,
                  ),
                  child: Stack(
                    children: [
                      for (final (index, spot) in spots.indexed)
                        _placed(context, index, spot, open),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  static String _read(int index, PlaceSpot spot) =>
      [spot.says ?? "${index + 1}", ?spot.look?.name].join(", ");

  Widget _placed(BuildContext context, int index, PlaceSpot spot, double open) {
    final there = layout.rectOf(index);
    final from = spot.from;
    final aimed = aim == index;
    Widget face(Size size) => _SpotFace(
      index: index,
      spot: spot,
      open: from == null ? 1 : open,
      incoming: aimed ? incoming : null,
      aimed: aimed,
      size: size,
      opens: opens?.at == index ? opens?.filling : null,
    );
    final at = from == null ? there : Rect.lerp(from, there, open)!;
    final press = onPressed;
    final shown = press == null
        ? Semantics(
            label: aimed
                ? _read(index, spot)
                : ["${index + 1}", ?spot.look?.name].join(", "),
            // What letting go does is told without asking.
            liveRegion: aimed,
            excludeSemantics: true,
            child: face(at.size),
          )
        : MouseRegion(
            onEnter: (_) => onTurned?.call(index),
            onExit: (_) => onTurned?.call(null),
            child: _AutofocusSpot(
              first: index == first,
              onTurned: (on) => onTurned?.call(on ? index : null),
              label: _read(index, spot),
              onPressed: () => press(index),
              child: face(at.size),
            ),
          );
    return Positioned.fromRect(
      key: ValueKey(index),
      rect: at,
      child: from == null
          ? Opacity(
              opacity: open,
              child: Transform.scale(scale: 0.9 + 0.1 * open, child: shown),
            )
          : shown,
    );
  }
}

class _AutofocusSpot extends HookWidget {
  const _AutofocusSpot({
    required this.first,
    required this.onTurned,
    required this.label,
    required this.onPressed,
    required this.child,
  });

  final bool first;
  final ValueChanged<bool> onTurned;
  final String label;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final node = useFocusNode();
    useEffect(() {
      if (!first) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) node.requestFocus();
      });
      return null;
    }, const []);
    return Pressable(
      focusNode: node,
      radius: context.shapes.medium,
      label: label,
      // A finger is on no spot until it presses one.
      onFocusChange: context.isMobile ? null : onTurned,
      onPressed: onPressed,
      child: child,
    );
  }
}

/// A spot on its way from a chip, where everything is on one line, to a spot,
/// where the name has a line of its own.
class _SpotFace extends StatelessWidget {
  const _SpotFace({
    required this.index,
    required this.spot,
    required this.open,
    required this.incoming,
    required this.aimed,
    required this.size,
    required this.opens,
  });

  final int index;
  final PlaceSpot spot;
  final double open;
  final PlaceLook? incoming;
  final bool aimed;
  final Size size;
  final Animation<double>? opens;

  static const _turns = Duration(milliseconds: 130);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: opens ?? kAlwaysDismissedAnimation,
    builder: (context, _) => _face(context, opens?.value ?? 0),
  );

  Widget _face(BuildContext context, double filled) {
    final still = MediaQuery.disableAnimationsOf(context);
    final turns = still ? Duration.zero : _turns;
    final colors = context.colors;
    final look = spot.look ?? incoming;
    final line = MediaQuery.textScalerOf(context).scale(14) * 18 / 14;
    // A phone has no keys, and a person may have taken the key away. The number
    // tells the spots apart then.
    final key = context.isMobile ? 0.0 : PlaceKey.widthOf(context, index);
    final number = key > 0 ? key : line * 0.6;
    const side = PlaceChip.side;
    const between = PlaceChip.between;
    double on(double closed, double opened) =>
        closed + (opened - closed) * open;
    final top = on((size.height - line) / 2, 7);
    final iconAt = on(
      side + (key > 0 ? key + between : 0),
      side + number + between,
    );
    final does = aimed ? spot.does : null;
    final fill = aimed
        ? colors.contentBrand.withValues(alpha: 0.24)
        : colors.contentPrimary.withValues(
            alpha: spot.look == null
                ? 0.03
                : spot.here
                ? 0.14
                : 0.07 * open,
          );
    return AnimatedContainer(
      duration: turns,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: context.shapes.mediumBorderRadius,
      ),
      child: Stack(
        children: [
          if (filled > 0)
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: filled,
                child: ColoredBox(
                  color: colors.contentBrand.withValues(alpha: 0.4),
                ),
              ),
            ),
          Positioned(
            left: side,
            top: top,
            height: line,
            width: number,
            child: key > 0
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: PlaceKey(index: index, lit: spot.here || aimed),
                  )
                : Opacity(
                    opacity: open,
                    child: Text(
                      "${index + 1}",
                      style: PlaceChip.styleOf(context)
                          .copyWith(color: colors.contentSecondary),
                    ),
                  ),
          ),
          if (look != null) ...[
            Positioned(
              left: iconAt,
              top: top,
              height: line,
              child: AnimatedOpacity(
                opacity: does == null ? 1 : 0,
                duration: turns,
                child: Center(child: look.iconOf(context, PlaceChip.icon)),
              ),
            ),
            Positioned(
              left: iconAt,
              right: 4,
              top: top,
              height: line,
              child: AnimatedOpacity(
                // The name crosses here while the row opens.
                opacity: does == null || open < 0.9 ? 0 : 1,
                duration: turns,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    does ?? spot.does ?? "",
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: Theme.of(context).textTheme.labelSmall!
                        .copyWith(color: colors.contentPrimary),
                  ),
                ),
              ),
            ),
            Positioned(
              left: on(iconAt + PlaceChip.icon + between, side),
              right: on(side, 5),
              top: on((size.height - line) / 2, size.height - 7 - line),
              height: line,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  look.name,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  style: PlaceChip.styleOf(context).copyWith(
                    color: spot.here || aimed
                        ? colors.contentPrimary
                        : colors.contentSecondary,
                    decoration: look.gone ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
