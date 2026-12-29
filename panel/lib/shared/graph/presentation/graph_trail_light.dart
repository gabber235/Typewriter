import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// The two lights of a [GraphTrail], over the elements.
///
/// What is so now stands before the lamp: all of it is lit, with a glow around
/// it, and nothing of that moves. What happened has an outline that stands off
/// it, clearer the newer it is, and flashes once as light comes to it along a
/// line. So the two differ in shape, and not only in color.
///
/// It paints on a layer of its own, so nothing else is painted again for it,
/// and only while light is on its way.
class GraphTrailLight extends HookWidget {
  const GraphTrailLight({
    required this.trail,
    required this.film,
    required this.layout,
    required this.viewport,
    this.pointed,
    super.key,
  });

  final GraphTrail? trail;

  /// How much of the [GraphFilm] shows.
  final double film;
  final GraphLayoutResult layout;
  final GraphViewportController viewport;

  /// The element a person points at. After a moment the light goes once more
  /// along the way that came there last.
  final GraphIdentifier? pointed;

  static const _rest = Duration(milliseconds: 500);

  @override
  Widget build(BuildContext context) {
    final trail = this.trail;
    final still = MediaQuery.disableAnimationsOf(context);
    final provider = useSingleTickerProvider();
    final motion = useMemoized(() => GraphTrailMotion(provider), [provider]);
    useEffect(() => motion.dispose, [motion]);
    useMemoized(() => motion.follow(trail, still: still), [
      motion,
      trail?.ways,
      still,
    ]);
    final latest = useRef(trail)..value = trail;
    useEffect(() {
      final pointed = this.pointed;
      if (pointed == null || still) return null;
      final resting = Timer(_rest, () {
        final way = latest.value?.ways.firstWhereOrNull(
          (way) => way.steps.any((step) => step.element == pointed),
        );
        if (way != null) motion.again(way);
      });
      return resting.cancel;
    }, [pointed, still]);
    if (trail == null || film == 0) return const SizedBox.expand();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _TrailPainter(
            motion: motion,
            moves: viewport.transformation,
            trail: trail,
            film: film,
            layout: layout,
          ),
        ),
      ),
    );
  }
}

class _TrailPainter extends CustomPainter {
  _TrailPainter({
    required this.motion,
    required this.moves,
    required this.trail,
    required this.film,
    required this.layout,
  }) : super(repaint: Listenable.merge([motion, moves]));

  final GraphTrailMotion motion;
  final ValueListenable<Matrix4> moves;
  final GraphTrail trail;
  final double film;
  final GraphLayoutResult layout;

  /// How long the tail of the light is, in pixels of the scene.
  static const _tail = 90.0;

  /// How far the outline of what happened stands off its element.
  static const _off = 4.0;

  double get _pixel => 1 / moves.value.getMaxScaleOnAxis();

  @override
  void paint(Canvas canvas, Size size) {
    final seen = MatrixUtils.inverseTransformRect(
      moves.value,
      Offset.zero & size,
    ).inflate(60);
    canvas
      ..save()
      ..transform(moves.value.storage);
    for (final MapEntry(key: id, value: glow) in trail.elements.entries) {
      final placed = layout.placementsById[id];
      if (placed == null || !placed.bounds.overlaps(seen)) continue;
      if (glow.steady > 0) _paintSteady(canvas, placed, glow);
      if (glow.fresh > 0) _paintHappened(canvas, placed, glow);
    }
    if (motion.moves) _paintTravels(canvas);
    canvas.restore();
  }

  Path _shapeOf(GraphPlacedElement placed, [double off = 0]) {
    final bounds = placed.bounds.inflate(off);
    return placed.element.sketch?.shape.getOuterPath(bounds) ??
        (Path()..addRRect(
          RRect.fromRectAndRadius(bounds, Radius.circular(10 + off)),
        ));
  }

  /// It is lit from behind for as long as it is so. The light only shines past
  /// it, so its words stay as they are.
  void _paintSteady(Canvas canvas, GraphPlacedElement placed, GraphGlow glow) {
    final shape = _shapeOf(placed);
    final shows = film * placed.presence * glow.steady;
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(placed.bounds.inflate(80))
          ..addPath(shape, Offset.zero),
      );
    for (final (reach, strength) in const [(26.0, 0.4), (8.0, 0.6)]) {
      canvas.drawPath(
        shape,
        Paint()
          ..color = FilmColors.glow.withValues(alpha: strength * shows)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, reach),
      );
    }
    canvas
      ..restore()
      ..save()
      ..clipPath(shape)
      ..drawPath(
        shape,
        Paint()
          ..color = FilmColors.bone.withValues(alpha: 0.9 * shows)
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(5, 3 * _pixel),
      )
      ..restore();
  }

  void _paintHappened(
    Canvas canvas,
    GraphPlacedElement placed,
    GraphGlow glow,
  ) {
    final since = motion.sinceArrival(placed.id);
    // The light has yet to get there.
    if (since != null && since < 0) return;
    final flash = since == null
        ? 0.0
        : pow(
            1 - clampDouble(since / GraphTrailMotion.flash, 0, 1),
            2.2,
          ).toDouble();
    final light = GraphFilm.lightOf(glow);
    final there = film * placed.presence;
    if (flash > 0) {
      canvas.drawPath(
        _shapeOf(placed),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = light.withValues(alpha: 0.5 * flash * there),
      );
    }
    final shows = there * max(flash, glow.fresh);
    final outline = _shapeOf(placed, _off);
    canvas.drawPath(
      outline,
      Paint()
        ..color = light.withValues(alpha: shows)
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1.75 + 2 * flash, 1.4 * _pixel),
    );
    if (glow.comesIn) _paintDoor(canvas, placed, light, shows, into: true);
    if (glow.goesOn) _paintDoor(canvas, placed, light, shows, into: false);
    if (glow.broken) _paintBroken(canvas, placed, there);
  }

  /// A piece of a line that comes from beyond the page, or goes on there.
  void _paintDoor(
    Canvas canvas,
    GraphPlacedElement placed,
    Color light,
    double shows, {
    required bool into,
  }) {
    const long = 34.0;
    final bounds = placed.bounds;
    final near = into
        ? bounds.centerLeft - const Offset(_off, 0)
        : bounds.centerRight + const Offset(_off, 0);
    final far = near + Offset(into ? -long : long, 0);
    canvas.drawLine(
      far,
      near,
      Paint()
        ..strokeWidth = 2.5
        ..shader = ui.Gradient.linear(far, near, [
          light.withValues(alpha: 0),
          light.withValues(alpha: shows),
        ]),
    );
    final tip = into ? near : far - const Offset(6, 0);
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx - 7, tip.dy - 5)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 7, tip.dy + 5),
      Paint()
        ..color = light.withValues(alpha: shows)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.5,
    );
  }

  /// A sign on the corner, as nobody should need to know the color red.
  void _paintBroken(Canvas canvas, GraphPlacedElement placed, double shows) {
    final size = max(1.0, 0.7 * _pixel);
    final at = placed.bounds.topRight + const Offset(1, -1);
    final mark = Paint()
      ..color = FilmColors.plate.withValues(alpha: shows)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4 * size;
    canvas
      ..drawCircle(
        at,
        10 * size,
        Paint()..color = FilmColors.plate.withValues(alpha: shows),
      )
      ..drawCircle(
        at,
        8.5 * size,
        Paint()..color = FilmColors.broken.withValues(alpha: shows),
      )
      ..drawLine(at + Offset(0, -4.2 * size), at + Offset(0, 0.8 * size), mark)
      ..drawLine(at + Offset(0, 4.2 * size), at + Offset(0, 4.25 * size), mark);
  }

  void _paintTravels(Canvas canvas) {
    final lines = {for (final placed in layout.edges) placed.edge.id: placed};
    for (final (id, gone) in motion.travels) {
      final line = lines[id];
      if (line == null) continue;
      _paintComet(
        canvas,
        line,
        Curves.easeInOut.transform(min(1, gone)),
        fades: 1 - clampDouble((gone - 1) * 2, 0, 1),
      );
    }
  }

  void _paintComet(
    Canvas canvas,
    GraphPlacedEdge line,
    double gone, {
    required double fades,
  }) {
    final (:way, head: arrow) = line.edge.path == null
        ? arrowedLine(line.path, pixel: _pixel)
        : (way: line.path, head: null);
    final metric = roundedPath(way, radius: 12).computeMetrics().firstOrNull;
    if (metric == null) return;
    final head = metric.length * gone;
    for (final (part, wide, strength) in const [
      (1.0, 3.0, 0.3),
      (0.6, 4.0, 0.5),
      (0.25, 5.0, 0.9),
    ]) {
      canvas.drawPath(
        metric.extractPath(max(0, head - _tail * part), head),
        Paint()
          ..color = FilmColors.bone.withValues(alpha: strength * fades * film)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = wide
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
      );
    }
    // The arrowhead takes the light over in its own shape.
    final arrived = clampDouble((gone - 0.9) / 0.1, 0, 1);
    if (arrow != null && arrived > 0) {
      canvas.drawPath(
        arrow,
        Paint()
          ..color = FilmColors.bone.withValues(
            alpha: 0.9 * arrived * fades * film,
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
      );
    }
    final point = metric.getTangentForOffset(head)?.position;
    if (point == null) return;
    canvas.drawCircle(
      point,
      11,
      Paint()
        ..color = FilmColors.glow.withValues(alpha: 0.75 * fades * film)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.trail != trail ||
      old.film != film ||
      old.motion != motion ||
      !identical(old.layout, layout);
}
