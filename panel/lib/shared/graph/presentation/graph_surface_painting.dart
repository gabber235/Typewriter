part of "graph_surface.dart";

const _corner = Radius.circular(10);

/// What the surface draws, from the ground up.
extension _GraphSurfacePainting on RenderGraphSurface {
  /// One pixel on screen, in the scene.
  double get _pixel => 1 / scale;

  void _paintScene(PaintingContext context, Offset offset) {
    void around(void Function(Canvas canvas) draw) {
      context.canvas
        ..save()
        ..translate(offset.dx, offset.dy);
      draw(context.canvas);
      context.canvas.restore();
    }

    final edges = visibleEdges;
    around((canvas) {
      _paintDots(canvas);
      for (final slot in hold.value.slots) {
        _paintSlot(canvas, slot);
      }
      _paintEdges(canvas, edges);
      _paintSketches(canvas);
    });
    _paintChildren(context, offset);
    around((canvas) {
      _paintLabels(canvas, edges);
      _paintNames(canvas);
      _paintCalls(canvas);
      _paintMarks(canvas);
    });
  }

  void _paintDots(Canvas canvas) {
    final cellSize = graphLayout.data.cellSize;
    final pattern = _dotPattern;
    final spacing = cellSize * pattern.stride;
    final nextStride = pattern.stride * 2;
    final retained = <Offset>[];
    final fading = <Offset>[];
    final startX = (viewport.left / spacing).ceil() * spacing;
    final startY = (viewport.top / spacing).ceil() * spacing;
    for (var x = startX; x <= viewport.right; x += spacing) {
      final column = (x / cellSize).round();
      for (var y = startY; y <= viewport.bottom; y += spacing) {
        final row = (y / cellSize).round();
        (column % nextStride == 0 && row % nextStride == 0 ? retained : fading)
            .add(Offset(x, y));
      }
    }
    final paint = Paint()
      ..strokeWidth = pattern.radius * 2
      ..strokeCap = StrokeCap.round
      ..color = style.dot;
    canvas.drawPoints(PointMode.points, retained, paint);
    if (pattern.fadingOpacity <= 0) return;
    canvas.drawPoints(
      PointMode.points,
      fading,
      paint
        ..color = style.dot.withValues(
          alpha: style.dot.a * pattern.fadingOpacity,
        ),
    );
  }

  _DotPattern get _dotPattern {
    const maximumDotsAcross = 32;
    final visibleGridIntervals =
        max(viewport.width, viewport.height) / graphLayout.data.cellSize;
    final level = max(0.0, log(visibleGridIntervals / maximumDotsAcross) / ln2);
    final completedLevels = level.floor();
    return _DotPattern(
      stride: 1 << completedLevels,
      fadingOpacity: 1 - (level - completedLevels),
      radius: 1.5 * pow(2, level),
    );
  }

  void _paintSlot(Canvas canvas, Rect slot) => canvas.drawRRect(
    RRect.fromRectAndRadius(slot, _corner),
    Paint()..color = style.light.withValues(alpha: 0.14),
  );

  void _paintEdges(Canvas canvas, List<GraphPlacedEdge> edges) {
    final any = light.lightsAny(edges);
    final anyBefore = lightBefore.lightsAny(edges);
    double lit(GraphLight by, GraphEdge edge) => by.lights(edge) ? 1 : 0;
    double quiet(GraphLight by, GraphEdge edge, {required bool any}) =>
        !by.lights(edge) && (any || by.open != null) ? 0.35 : 1;
    // Comparing whole lines would cost more than drawing them.
    final lights = Map<GraphPlacedEdge, double>.identity()
      ..addEntries([
        for (final placed in edges)
          MapEntry(
            placed,
            lerpDouble(
              lit(lightBefore, placed.edge),
              lit(light, placed.edge),
              turned,
            )!,
          ),
      ]);
    // From afar a page is its groups, and what leads from one to another is
    // only a hint of itself.
    final far = 1 - clampDouble((scale - 0.3) / 0.25, 0, 1);
    // What is lit lies on top, also where lines share their way.
    for (final placed in edges.sortedBy<num>((it) => lights[it]!)) {
      final shows =
          lerpDouble(
            quiet(lightBefore, placed.edge, any: anyBefore),
            quiet(light, placed.edge, any: any),
            turned,
          )! *
          lerpDouble(1 - far * _longOf(placed), 1, lights[placed]!)!;
      // Lines that share their way must not get darker there, so a quiet one
      // takes the color of the ground and does not let it through.
      final color = Color.lerp(
        style.ground,
        Color.lerp(
          placed.edge.color.withValues(alpha: 1),
          style.light,
          lights[placed]!,
        ),
        shows,
      )!.withValues(alpha: placed.presence);
      _paintLine(
        canvas,
        placed.path,
        color,
        arrow: placed.edge.path == null,
        width: 2 + lights[placed]! * 0.5,
      );
    }
  }

  /// How much of a long way [line] goes, up to what steps back from afar.
  double _longOf(GraphPlacedEdge line) {
    final way = line.bounds.longestSide / graphLayout.data.cellSize;
    return clampDouble((way - 8) / 12, 0, 1) * 0.55;
  }

  void _paintLine(
    Canvas canvas,
    List<Offset> corners,
    Color color, {
    required bool arrow,
    double width = 2,
  }) {
    if (corners.length < 2) return;
    // Far away a line stays as thin as it can be seen.
    final thick = max(width, 1.2 * _pixel);
    final paint = Paint()
      ..color = color
      ..strokeWidth = thick
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (!arrow) {
      canvas.drawPath(roundedPath(corners, radius: 12), paint);
      return;
    }
    final end = corners.last;
    final way = end - corners[corners.length - 2];
    if (way.distance == 0) {
      canvas.drawPath(roundedPath(corners, radius: 12), paint);
      return;
    }
    final along = way / way.distance;
    final aside = Offset(-along.dy, along.dx);
    final length = min(max(9.0, 4.5 * _pixel), way.distance * 0.7);
    final tip = end - along * min(3, way.distance * 0.1);
    final base = tip - along * length;
    canvas
      ..drawPath(
        roundedPath([...corners.take(corners.length - 1), base], radius: 12),
        paint..strokeCap = StrokeCap.butt,
      )
      ..drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(
            base.dx + aside.dx * length * 0.52,
            base.dy + aside.dy * length * 0.52,
          )
          ..lineTo(
            base.dx - aside.dx * length * 0.52,
            base.dy - aside.dy * length * 0.52,
          )
          ..close(),
        Paint()
          ..color = color
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
  }

  double _opennessOf(GraphIdentifier id) {
    double open(GraphLight by) => by.open?.contains(id) ?? true ? 1 : 0.32;
    return lerpDouble(open(lightBefore), open(light), turned)!;
  }

  void _paintSketches(Canvas canvas) {
    for (final placed in graphLayout.paintOrder) {
      final sketch = placed.element.sketch;
      if (sketch == null || !placed.isVisibleIn(viewport)) continue;
      final mounted = visibleIds.contains(placed.id);
      if (mounted && detail == 1) continue;
      final shows = placed.presence * _opennessOf(placed.id);
      final shape = RRect.fromRectAndRadius(placed.bounds, _corner);
      if (light.selected.contains(placed.id)) {
        canvas.drawRRect(
          shape.inflate(max(3, 2 * _pixel)),
          Paint()..color = style.light.withValues(alpha: shows),
        );
      }
      // The smaller it gets, the more it is only its color.
      final near = clampDouble((scale - 0.12) / (0.58 - 0.12), 0, 1);
      final ground = Color.lerp(
        Color.lerp(sketch.ground, sketch.accent, 0.72),
        sketch.ground,
        near,
      )!;
      canvas.drawRRect(
        shape,
        Paint()..color = ground.withValues(alpha: ground.a * shows),
      );
      final room = placed.bounds.width - 24;
      // Its name waits until the one on the card is gone, so there is never
      // one over the other.
      final waits = mounted ? clampDouble(1 - detail * 2, 0, 1) : 1.0;
      final readable = clampDouble((scale - 0.34) / 0.03, 0, 1) * waits;
      if (room < 40 || readable == 0) continue;
      final words = _word(sketch.label, 25, room, 600);
      _paintWords(
        canvas,
        words,
        placed.bounds.center - Offset(words.width / 2, words.height / 2),
        shows * readable,
      );
    }
  }

  void _paintChildren(PaintingContext context, Offset offset) {
    void each(
      PaintingContext context,
      bool Function(GraphPlacedElement) which,
    ) {
      var child = firstChild;
      while (child != null) {
        final parentData = child.parentData! as GraphSurfaceParentData;
        if (which(parentData.placed!)) {
          final openness = _opennessOf(parentData.placed!.id);
          final at = parentData.offset + offset;
          if (openness == 1) {
            context.paintChild(child, at);
          } else {
            final faded = child;
            context.pushOpacity(
              at,
              (openness * 255).round(),
              (context, at) => context.paintChild(faded, at),
            );
          }
        }
        child = parentData.nextSibling;
      }
    }

    final held = graphLayout.movingIds;
    each(
      context,
      (placed) =>
          (placed.element.sketch == null || detail == 1) &&
          !held.contains(placed.id),
    );
    if (detail > 0 && detail < 1) {
      _children.layer = context.pushOpacity(
        offset,
        (detail * 255).round(),
        (context, _) => each(
          context,
          (placed) =>
              placed.element.sketch != null && !held.contains(placed.id),
        ),
        oldLayer: _children.layer,
      );
    } else {
      _children.layer = null;
    }
    if (held.isEmpty) return;
    // What a person holds lies above all others.
    context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    for (final id in held) {
      final placed = graphLayout.placementsById[id];
      if (placed == null || !placed.element.takesFocus) continue;
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(
          placed.bounds.shift(const Offset(0, 8)),
          _corner,
        ),
        Paint()
          ..color = style.shadow.withValues(alpha: 0.24)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }
    context.canvas.restore();
    each(context, (placed) => detail > 0 && held.contains(placed.id));
  }

  void _paintLabels(Canvas canvas, List<GraphPlacedEdge> edges) {
    final readable = clampDouble((scale - 0.5) / 0.12, 0, 1);
    if (readable == 0) return;
    final any = light.lightsAny(edges);
    TextPainter wordsOf(String label) => _word(label, 12, 120, 600);
    final places = _labels.place(
      graphLayout.glides ? edges : graphLayout.edges,
      graphLayout.paintOrder
          .where((placed) => placed.element.takesFocus)
          .map((placed) => placed.bounds),
      measure: (label) => wordsOf(label).size,
    );
    for (final placed in edges) {
      final area = places[placed];
      if (area == null) continue;
      final shows =
          placed.presence *
          readable *
          (any && !light.lights(placed.edge) ? 0.45 : 1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(area, const Radius.circular(6)),
        Paint()..color = style.ground.withValues(alpha: 0.8 * readable),
      );
      final words = wordsOf(placed.edge.label!);
      _paintWords(
        canvas,
        words,
        area.center - words.size.center(Offset.zero),
        shows,
      );
    }
  }

  /// Far away only where a line of elements begins has its name, always as
  /// large, and never one over another.
  void _paintNames(Canvas canvas) {
    final shows = 1 - clampDouble((scale - 0.3) / 0.06, 0, 1);
    if (shows == 0) return;
    Rect aboveOf(GraphPlacedElement placed, TextPainter words) => Rect.fromLTWH(
      placed.bounds.left,
      placed.bounds.top - (words.height + 4) * _pixel,
      words.width * _pixel,
      words.height * _pixel,
    );
    final taken = <Rect>[];
    bool free(Rect area) => !taken.any(area.inflate(4 * _pixel).overlaps);
    for (final placed in graphLayout.landmarks) {
      final label = placed.element.sketch!.label;
      var words = _word(label, 12, 180, 600);
      var area = _abovePlaced(aboveOf(placed, words));
      if (!free(area)) {
        // Between others it takes the room there is.
        final whole = aboveOf(placed, words);
        final end = graphLayout.paintOrder
            .map((placed) => placed.bounds)
            .followedBy(taken)
            .where(whole.overlaps)
            .map((other) => other.left)
            .fold(whole.right, min);
        final room = (end - whole.left) / _pixel - 4;
        if (room < 48) continue;
        // In steps, so a zoom does not cut it again in every frame.
        words = _word(label, 12, (room / 8).floorToDouble() * 8, 600);
        area = aboveOf(placed, words);
        if (!free(area)) continue;
      }
      if (!area.overlaps(viewport)) continue;
      taken.add(area);
      _paintName(canvas, words, area, shows, ground: 0.85);
    }
    // The one a person looks at has all of its name, over any other.
    if (graphLayout.placementsById[marks.pointed] case final placed?) {
      final label = placed.element.sketch?.label;
      if (label == null) return;
      final words = _word(label, 12, 320, 600);
      _paintName(canvas, words, aboveOf(placed, words), shows, ground: 1);
    }
  }

  /// What calls for a look has a dot that never gets too small to see, and
  /// tells about it to a person who points at it. A card tells that itself.
  void _paintCalls(Canvas canvas) {
    double showsOf(GraphPlacedElement placed) =>
        placed.presence *
        _opennessOf(placed.id) *
        (visibleIds.contains(placed.id) ? 1 - detail : 1);
    final radius = max(7.0, 4 * _pixel);
    for (final placed in graphLayout.paintOrder) {
      final sketch = placed.element.sketch;
      final mark = sketch?.mark;
      if (sketch == null || mark == null) continue;
      if (!placed.isVisibleIn(viewport.inflate(radius))) continue;
      final shows = showsOf(placed);
      if (shows <= 0) continue;
      final at = placed.bounds.topRight;
      canvas
        ..drawCircle(
          at,
          radius + 1.5 * _pixel,
          Paint()..color = style.ground.withValues(alpha: shows),
        )
        ..drawCircle(
          at,
          radius,
          Paint()..color = mark.withValues(alpha: mark.a * shows),
        );
    }
    final pointed = graphLayout.placementsById[marks.pointed];
    if (pointed?.element.sketch?.note case final note?) {
      final words = _word(note, 12, 420, 500);
      _paintName(
        canvas,
        words,
        Rect.fromLTWH(
          pointed!.bounds.left,
          pointed.bounds.bottom + 6 * _pixel,
          words.width * _pixel,
          words.height * _pixel,
        ),
        showsOf(pointed),
        ground: 1,
      );
    }
  }

  void _paintName(
    Canvas canvas,
    TextPainter words,
    Rect area,
    double shows, {
    required double ground,
  }) {
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          area.inflate(2 * _pixel),
          Radius.circular(4 * _pixel),
        ),
        Paint()..color = style.ground.withValues(alpha: ground * shows),
      )
      ..save()
      ..translate(area.left, area.top)
      ..scale(_pixel);
    _paintWords(canvas, words, Offset.zero, shows);
    canvas.restore();
  }

  /// Raises [area] until it hides no element.
  Rect _abovePlaced(Rect area) {
    var raised = area;
    for (var i = 0; i < 4; i++) {
      final hidden = graphLayout.paintOrder
          .where((placed) => placed.bounds.overlaps(raised))
          .map((placed) => placed.bounds.top)
          .minOrNull;
      if (hidden == null) break;
      raised = raised.translate(0, hidden - 4 * _pixel - raised.bottom);
    }
    return raised;
  }

  void _paintMarks(Canvas canvas) {
    final guide = Paint()
      ..color = style.light.withValues(alpha: 0.7)
      ..strokeWidth = _pixel;
    for (final (from, to) in hold.value.guides) {
      canvas.drawLine(from, to, guide);
    }
    final ring = Paint()
      ..color = style.light
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(2.5, 2 * _pixel);
    for (final touched in marks.rings) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(touched.inflate(2), const Radius.circular(12)),
        ring,
      );
    }
    if (marks.box case final box?) {
      final shape = RRect.fromRectAndRadius(box, Radius.circular(6 * _pixel));
      canvas
        ..drawRRect(shape, Paint()..color = style.light.withValues(alpha: 0.1))
        ..drawRRect(
          shape,
          Paint()
            ..color = style.light.withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 * _pixel,
        );
    }
    if (marks.draft case final corners?) {
      _paintLine(canvas, corners, style.light, arrow: true, width: 2.5);
    }
  }

  TextPainter _word(String text, double size, double room, double weight) =>
      _words[(text, size, room, weight)] ??= _cutWord(text, size, room, weight);

  TextPainter _cutWord(String text, double size, double room, double weight) {
    final shown = text.shortened((shown) {
      final words = _line(shown, size, weight)..layout();
      final fits = words.width <= room;
      words.dispose();
      return fits;
    });
    return _line(shown, size, weight)..layout(maxWidth: room);
  }

  TextPainter _line(String text, double size, double weight) => TextPainter(
    text: TextSpan(
      text: text,
      style: style.label.copyWith(
        fontSize: size,
        // The font is variable, so only its axis changes the weight.
        fontVariations: [.weight(weight)],
      ),
    ),
    maxLines: 1,
    ellipsis: "…",
    textDirection: TextDirection.ltr,
  );

  void _paintWords(Canvas canvas, TextPainter words, Offset at, double shows) {
    if (shows <= 0) return;
    if (shows >= 1) return words.paint(canvas, at);
    canvas.saveLayer(
      at & words.size,
      Paint()..color = style.shadow.withValues(alpha: shows),
    );
    words.paint(canvas, at);
    canvas.restore();
  }
}

class _DotPattern {
  const _DotPattern({
    required this.stride,
    required this.fadingOpacity,
    required this.radius,
  });

  final int stride;
  final double fadingOpacity;
  final double radius;
}
