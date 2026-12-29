import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// The light that moves over a [GraphTrail]. It runs along the way in the
/// rhythm it happened in, and each element lights up as it arrives. What goes on
/// now is scanned until it is over.
///
/// It paints on a layer of its own, so nothing else is painted again for it.
class GraphTrailLight extends HookWidget {
  const GraphTrailLight({
    required this.trail,
    required this.film,
    required this.layout,
    required this.viewport,
    super.key,
  });

  final GraphTrail? trail;

  /// How much of the [GraphFilm] shows.
  final double film;
  final GraphLayoutResult layout;
  final GraphViewportController viewport;

  /// One time along the whole way, with the rest after it.
  static const _lap = Duration(milliseconds: 5200);

  @override
  Widget build(BuildContext context) {
    final trail = this.trail;
    final alive = trail?.elements.values.any((it) => it.alive) ?? false;
    final still = MediaQuery.disableAnimationsOf(context);
    final lap = useAnimationController(duration: _lap);
    final steps = trail?.elements.length ?? 0;
    useEffect(() {
      if (still || trail == null || film == 0) {
        lap.value = 1;
      } else {
        unawaited(alive ? lap.repeat() : lap.forward(from: 0));
      }
      return null;
    }, [still, trail == null, alive, steps, film == 0]);
    if (trail == null || film == 0) return const SizedBox.expand();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _TrailPainter(
            lap: lap,
            moves: viewport.transformation,
            trail: trail,
            film: film,
            layout: layout,
            still: still,
          ),
        ),
      ),
    );
  }
}

class _TrailPainter extends CustomPainter {
  _TrailPainter({
    required this.lap,
    required this.moves,
    required this.trail,
    required this.film,
    required this.layout,
    required this.still,
  }) : super(repaint: Listenable.merge([lap, moves]));

  final Animation<double> lap;
  final ValueListenable<Matrix4> moves;
  final GraphTrail trail;
  final double film;
  final GraphLayoutResult layout;
  final bool still;

  /// How much of a lap the way takes. Then it rests.
  static const _way = 0.7;

  /// How much of the way the light takes for one line, at most.
  static const _leg = 0.16;

  /// How long the tail of the light is, in pixels of the scene.
  static const _tail = 90.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..transform(moves.value.storage);
    for (final MapEntry(key: id, value: glow) in trail.elements.entries) {
      if (glow.alive) _paintAlive(canvas, id, glow);
    }
    if (!still && lap.value < 1) _paintRun(canvas, lap.value / _way);
    canvas.restore();
  }

  Path? _shapeOf(GraphIdentifier id) {
    final placed = layout.placementsById[id];
    return placed?.element.sketch?.shape.getOuterPath(placed.bounds) ??
        switch (placed?.bounds) {
          final bounds? =>
            Path()..addRRect(
              RRect.fromRectAndRadius(bounds, const Radius.circular(10)),
            ),
          null => null,
        };
  }

  /// A light goes over it from side to side, as over what is looked at.
  void _paintAlive(Canvas canvas, GraphIdentifier id, GraphGlow glow) {
    final shape = _shapeOf(id);
    if (shape == null) return;
    final film = this.film * glow.shows;
    final area = shape.getBounds();
    final beat = still ? 0.5 : (lap.value * 3) % 1;
    final breath = still ? 0.7 : 0.5 + 0.5 * cos(beat * 2 * pi);
    final color = GraphFilm.lightOf(glow);
    canvas.drawPath(
      shape,
      Paint()
        ..color = color.withValues(alpha: film * (0.25 + 0.4 * breath))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 + 4 * breath),
    );
    if (still) return;
    const reach = 54.0;
    final at = area.left - reach + (area.width + 2 * reach) * beat;
    canvas
      ..save()
      ..clipPath(shape)
      ..drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(at - reach, 0),
            Offset(at + 6, 0),
            [
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.42 * film),
              FilmColors.bone.withValues(alpha: 0.7 * film),
              color.withValues(alpha: 0),
            ],
            const [0, 0.85, 0.93, 1],
          ),
      )
      ..restore();
  }

  void _paintRun(Canvas canvas, double at) {
    final lines = {for (final placed in layout.edges) placed.edge.id: placed};
    var before = 0.0;
    var first = true;
    for (final MapEntry(key: id, value: arrives) in trail.lines.entries) {
      final line = lines[id];
      if (line == null) continue;
      if (first) _paintArrival(canvas, line.source.id, at);
      first = false;
      final leaves = max(before, arrives - _leg);
      before = arrives;
      _paintArrival(canvas, line.target.id, at - arrives);
      final gone = (at - leaves) / max(0.02, arrives - leaves);
      // The tail still comes in when the head is there.
      if (gone <= 0 || gone > 1.5) continue;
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
        ? arrowedLine(line.path, pixel: 1 / moves.value.getMaxScaleOnAxis())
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

  /// All of an element lights up as the light gets there, and goes out slowly.
  void _paintArrival(Canvas canvas, GraphIdentifier id, double since) {
    if (since < 0 || since > 0.4) return;
    final shape = _shapeOf(id);
    if (shape == null) return;
    final shows = pow(1 - since / 0.4, 2.2) * film;
    canvas.drawPath(
      shape,
      Paint()
        ..blendMode = BlendMode.plus
        ..color = FilmColors.glow.withValues(alpha: 0.4 * shows),
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.trail != trail ||
      old.film != film ||
      old.still != still ||
      !identical(old.layout, layout);
}
