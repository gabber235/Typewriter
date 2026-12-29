import "package:typewriter_panel/typewriter_panel.dart";

/// The whole graph in the corner of its place, with the part that is on screen
/// lit. Pressing or dragging in it goes there, and a double click shows all.
///
/// Every [Graph] has one by itself. It steps back while all of the graph shows
/// and where it would take too much of a small place. It only repeats what the
/// graph holds, so the keyboard and a screen reader pass it by: they walk
/// through the items themselves, and [BoardCommands.showAll] shows them all.
class GraphMinimap extends HookWidget {
  const GraphMinimap({
    required this.layout,
    required this.viewport,
    required this.size,
    this.hold,
    this.above = 0,
    this.trail,
    this.film = 0,
    super.key,
  });

  final GraphLayoutResult layout;
  final GraphViewportController viewport;

  /// The place of the graph on the page.
  final Size size;

  /// How far a person moved the elements that they hold.
  final ValueListenable<GraphHold>? hold;

  /// The room below it that something else takes.
  final double above;

  /// What shows on the [GraphFilm], and how much of the film shows.
  final GraphTrail? trail;
  final double film;

  static const _largest = Size(168, 112);

  /// Below this the graph needs its corner for itself.
  static const _smallestPlace = Size(440, 300);

  /// Where a map of [size] shows the scene, which holds [content].
  static Matrix4 _fit(Rect content, Size size) {
    final scale = size.width / content.width;
    return Matrix4.diagonal3Values(scale, scale, 1)
      ..translateByDouble(-content.left, -content.top, 0, 1);
  }

  static Size _sizeOf(Rect content) =>
      applyBoxFit(BoxFit.contain, content.size, _largest).destination;

  @override
  Widget build(BuildContext context) {
    final all = layout.bounds;
    final roomy =
        size.width >= _smallestPlace.width &&
        size.height >= _smallestPlace.height;
    final useful = useListenableSelector(
      viewport.transformation,
      () => all != null && !viewport.shows(all, size),
    );
    final shown = roomy && useful;
    final still = MediaQuery.disableAnimationsOf(context);
    // How far the pointer holds the lit part from its middle, on the map.
    final held = useRef(Offset.zero);
    final pressed = useRef<PointerDownEvent?>(null);
    // From a double click on, the press moves nothing anymore.
    final showsAll = useRef(false);
    if (all == null || context.isMobile) return const SizedBox.shrink();

    final colors = context.colors;
    // Never flatter than a map can be read, and with some air around it.
    final content = all.inflate(all.longestSide * 0.06);
    return Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space4)
            .copyWith(bottom: context.spacing.space4 + above),
        child: IgnorePointer(
          ignoring: !shown,
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: still ? Duration.zero : const Duration(milliseconds: 260),
            curve: Curves.easeInOut,
            child: TweenAnimationBuilder(
              tween: RectTween(end: content),
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              curve: Curves.easeInOutCubic,
              builder: (context, content, _) {
                final map = _sizeOf(content!);
                final toMap = _fit(content, map);
                Rect lit() =>
                    MatrixUtils.transformRect(toMap, viewport.visible(size));
                void lookAt(Offset at, {required bool jumps}) {
                  final middle = MatrixUtils.transformPoint(
                    Matrix4.inverted(toMap),
                    at + held.value,
                  );
                  viewport.lookAt(
                    Offset(
                      clampDouble(middle.dx, all.left, all.right),
                      clampDouble(middle.dy, all.top, all.bottom),
                    ),
                    size,
                    animate: jumps,
                  );
                }

                return RawGestureDetector(
                  // What is dropped here still falls on the graph below.
                  behavior: HitTestBehavior.translucent,
                  excludeFromSemantics: true,
                  gestures: {
                    EagerGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          EagerGestureRecognizer
                        >(EagerGestureRecognizer.new, (_) {}),
                  },
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (down) {
                      final before = pressed.value;
                      showsAll.value =
                          before != null &&
                          down.timeStamp - before.timeStamp <
                              kDoubleTapTimeout &&
                          (down.position - before.position).distance <
                              kDoubleTapSlop;
                      pressed.value = showsAll.value ? null : down;
                      if (showsAll.value) return viewport.showAll(all, size);
                      final part = lit();
                      final grabs = part.contains(down.localPosition);
                      held.value = grabs
                          ? part.center - down.localPosition
                          : Offset.zero;
                      if (!grabs) lookAt(down.localPosition, jumps: true);
                    },
                    onPointerMove: (move) {
                      if (showsAll.value) return;
                      lookAt(
                        move.localPosition,
                        // It catches up with a pointer that went ahead.
                        jumps: viewport.moving,
                      );
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      hitTestBehavior: HitTestBehavior.translucent,
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: map,
                            painter: _MapPainter(
                              layout: layout,
                              toMap: toMap,
                              lit: lit,
                              moves: viewport.transformation,
                              ground: colors.surface.withValues(alpha: 0.94),
                              light: colors.contentPrimary,
                              plain: colors.contentSecondary,
                              shadow: colors.shadow,
                              trail: trail,
                              film: film,
                            ),
                            // A layer of its own, so a drag never paints the
                            // rest of the map again.
                            child: switch (hold) {
                              final hold? when layout.movingIds.isNotEmpty =>
                                RepaintBoundary(
                                  child: CustomPaint(
                                    size: map,
                                    painter: _HeldPainter(
                                      layout: layout,
                                      toMap: toMap,
                                      hold: hold,
                                      plain: colors.contentSecondary,
                                    ),
                                  ),
                                ),
                              _ => null,
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The map tells where things are; the graph itself is what a person reads.
const _quiet = 0.65;

/// What others lie on never hides them.
const _ground = 0.2;

void _paintElement(
  Canvas canvas,
  GraphPlacedElement placed,
  Rect rect,
  Color plain, {
  Color? film,
  GraphGlow? glow,
  double amount = 0,
}) {
  // One item stays apart from the next, however small they get.
  final shown = rect.deflate(min(0.5, rect.shortestSide / 6));
  final own = placed.element.color ?? plain;
  final color = film == null ? own : Color.lerp(own, film, amount)!;
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      shown,
      Radius.circular(min(2.5, shown.shortestSide / 3)),
    ),
    Paint()
      ..color = color.withValues(
        alpha:
            color.a *
            (placed.element.carries ? _ground : _quiet) *
            placed.presence,
      ),
  );
  if (glow == null || amount == 0) return;
  final light = GraphFilm.lightOf(glow);
  // Full for what is so now and a ring for what happened, as on the graph.
  for (final (share, color, ring) in [
    (glow.steady, FilmColors.bone, false),
    (glow.fresh, light, true),
  ]) {
    if (share == 0) continue;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        ring ? shown.inflate(1) : shown,
        const Radius.circular(2),
      ),
      Paint()
        ..color = color.withValues(alpha: share * amount * placed.presence)
        ..style = ring ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = 1,
    );
  }
}

/// The elements in the hand of a person, where they hold them now.
class _HeldPainter extends CustomPainter {
  _HeldPainter({
    required this.layout,
    required this.toMap,
    required this.hold,
    required this.plain,
  }) : super(repaint: hold);

  final GraphLayoutResult layout;
  final Matrix4 toMap;
  final ValueListenable<GraphHold> hold;
  final Color plain;

  @override
  void paint(Canvas canvas, Size size) {
    for (final id in layout.movingIds) {
      final placed = layout.placementsById[id];
      if (placed == null || !placed.element.takesFocus) continue;
      final rect = MatrixUtils.transformRect(
        toMap,
        placed.bounds.shift(hold.value.by),
      );
      // The map only grows after the drop, so beyond it they wait at its edge.
      final at = Offset(
        clampDouble(rect.left, 0, max(0, size.width - rect.width)),
        clampDouble(rect.top, 0, max(0, size.height - rect.height)),
      );
      _paintElement(canvas, placed, at & rect.size, plain);
    }
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_HeldPainter old) =>
      !identical(old.layout, layout) ||
      old.toMap != toMap ||
      old.hold != hold ||
      old.plain != plain;
}

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.layout,
    required this.toMap,
    required this.lit,
    required this.moves,
    required this.ground,
    required this.light,
    required this.plain,
    required this.shadow,
    required this.trail,
    required this.film,
  }) : super(repaint: moves);

  final GraphLayoutResult layout;
  final Matrix4 toMap;

  /// Where the part on screen is on the map, read while it paints.
  final Rect Function() lit;
  final Listenable moves;
  final Color ground;
  final Color light;
  final Color plain;
  final Color shadow;
  final GraphTrail? trail;
  final double film;

  static const _corner = Radius.circular(10);

  /// So much of the lit part stays on the map when a person went far away.
  static const _leftOver = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(area, _corner);
    canvas
      ..drawRRect(
        shape.shift(const Offset(0, 2)),
        Paint()
          ..color = shadow.withValues(alpha: 0.1)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawRRect(shape, Paint()..color = ground)
      ..save()
      ..clipRRect(shape);

    final part = lit();
    final left = clampDouble(part.left, 0, size.width - _leftOver);
    final top = clampDouble(part.top, 0, size.height - _leftOver);
    final frame = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        left,
        top,
        clampDouble(part.right, left + _leftOver, size.width),
        clampDouble(part.bottom, top + _leftOver, size.height),
      ).deflate(1),
      const Radius.circular(6),
    );
    canvas.drawRRect(frame, Paint()..color = light.withValues(alpha: 0.09));
    for (final placed in layout.paintOrder) {
      if (!placed.element.takesFocus) continue;
      if (layout.movingIds.contains(placed.id)) continue;
      _paintElement(
        canvas,
        placed,
        MatrixUtils.transformRect(toMap, placed.bounds),
        plain,
        film: FilmColors.faint,
        glow: trail?.elements[placed.id],
        amount: film,
      );
    }
    canvas
      ..drawRRect(
        frame,
        Paint()
          ..color = light.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..restore();
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_MapPainter old) =>
      !identical(old.layout, layout) ||
      old.toMap != toMap ||
      old.ground != ground ||
      old.light != light ||
      old.plain != plain ||
      old.trail != trail ||
      old.film != film;
}
