part of "graph_surface.dart";

/// How large the title of a carrier is on screen while it is too far away to
/// read on the carrier itself.
const _titleSize = 13.0;

/// How far such a title may run when its carrier is smaller.
const _titleReach = 220.0;

/// Draws the elements that others lie on, below the lines.
extension _GraphGroundPainting on RenderGraphSurface {
  Iterable<GraphPlacedElement> get _grounds => graphLayout.paintOrder
      .takeWhile((placed) => placed.element.carries)
      .where((placed) => placed.isVisibleIn(viewport));

  void _paintGrounds(
    PaintingContext context,
    Offset offset,
    PageDrawing? drawing,
  ) {
    context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    for (final placed in _grounds) {
      final sketch = placed.element.sketch;
      if (sketch == null) continue;
      final shape = _shapeOf(placed.id, placed.bounds);
      if (!(visibleIds.contains(placed.id) && detail == 1)) {
        context.canvas.drawPath(
          shape,
          Paint()
            ..color = _groundOf(placed, sketch).withValues(
              alpha:
                  sketch.ground.a *
                  placed.presence *
                  _opennessOf(placed.id) *
                  _shownAt(placed, drawing),
            ),
        );
      }
      final taken = hold.value.grounds[placed.id] ?? 0;
      if (taken > 0) {
        context.canvas.drawPath(
          shape,
          Paint()..color = sketch.ink.withValues(alpha: 0.13 * taken),
        );
      }
    }
    context.canvas.restore();
    final shown = clampDouble(detail * 1.8 - 0.8, 0, 1);
    bool carries(GraphPlacedElement placed) => placed.element.carries;
    if (detail > 0 && detail < 1) {
      _groundLayer.layer = context.pushOpacity(
        offset,
        (shown * 255).round(),
        (context, _) => _paintEach(context, offset, carries),
        oldLayer: _groundLayer.layer,
      );
    } else {
      _groundLayer.layer = null;
      if (detail == 1) _paintEach(context, offset, carries);
    }
  }

  Color _groundOf(GraphPlacedElement placed, GraphSketch sketch) =>
      Color.lerp(sketch.ground, FilmColors.words, film)!;

  /// The titles of carriers from afar. They stand on the upper edge, where no
  /// card on the carrier can cover them, and stay as large on screen. One runs
  /// on past its carrier until something else is in its way.
  List<(GraphPlacedElement, TextPainter, Rect)> _groundTitles() {
    if (detail == 1) return const [];
    return [
      for (final placed in _grounds)
        if (placed.element.sketch case final sketch?)
          if (sketch.label.isNotEmpty)
            if (_titleRoom(placed) case final room when room > 36)
              if (_word(
                    sketch.label,
                    _titleSize,
                    (room / 8).floorToDouble() * 8,
                    650,
                    Color.lerp(sketch.ink, FilmColors.words, film),
                  )
                  case final words)
                (
                  placed,
                  words,
                  Rect.fromLTWH(
                    placed.bounds.left + 4 * _pixel,
                    placed.bounds.top - (words.height + 2) * _pixel,
                    words.width * _pixel,
                    words.height * _pixel,
                  ),
                ),
    ];
  }

  /// How wide the title of [placed] can be on screen.
  double _titleRoom(GraphPlacedElement placed) {
    final bounds = placed.bounds;
    final own = bounds.width / _pixel - 8;
    if (own >= _titleReach) return own;
    final strip = Rect.fromLTRB(
      bounds.right,
      bounds.top - 1.6 * _titleSize * _pixel,
      bounds.left + _titleReach * _pixel,
      bounds.top,
    );
    final end = graphLayout.paintOrder
        // An area around it leaves the title where it is.
        .where((other) => !other.bounds.contains(bounds.topLeft))
        .map((other) => other.bounds)
        .where(strip.overlaps)
        .map((other) => other.left)
        .fold(strip.right, min);
    return (end - bounds.left) / _pixel - 8;
  }

  void _paintGroundTitles(Canvas canvas, PageDrawing? drawing) {
    final shows = clampDouble((0.6 - detail) / 0.6, 0, 1);
    for (final (placed, words, area) in _groundTitles()) {
      canvas
        ..save()
        ..translate(area.left, area.top)
        ..scale(_pixel);
      _paintWords(
        canvas,
        words,
        Offset.zero,
        shows * placed.presence * _shownAt(placed, drawing),
      );
      canvas.restore();
    }
  }
}
