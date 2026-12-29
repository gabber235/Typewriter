part of "graph_surface.dart";

const _corner = Radius.circular(10);

/// How far a line begins under an element whose outline may step back.
const _under = 14.0;

/// How large the name of an element is while it stands for all of it.
const _far = 25.0;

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
    final drawing = this.drawing;
    around((canvas) {
      if (film > 0) _paintFilm(canvas);
      _paintDots(canvas, drawing);
    });
    _paintGrounds(context, offset, drawing);
    around((canvas) {
      for (final MapEntry(key: id, value: slot) in hold.value.slots.entries) {
        canvas.drawPath(
          _shapeOf(id, slot),
          Paint()..color = style.light.withValues(alpha: 0.18),
        );
      }
      _paintEdges(canvas, edges, drawing);
      if (film > 0) _paintGlow(canvas);
      _paintSketches(canvas, drawing);
    });
    _paintChildren(context, offset);
    around((canvas) {
      if (film > 0) _paintRims(canvas);
      _paintLabels(canvas, edges, drawing);
      _paintGroundTitles(canvas, drawing);
      _paintNames(canvas, drawing);
      _paintCalls(canvas, drawing);
      _paintMarks(canvas);
    });
  }

  GraphGlow? _glowOf(GraphIdentifier id) => trail?.elements[id];

  /// The film itself, lightest in the middle, as if it hangs before a lamp.
  void _paintFilm(Canvas canvas) => canvas.drawRect(
    viewport,
    Paint()
      ..shader = ui.Gradient.radial(
        viewport.center,
        viewport.longestSide * 0.62,
        [
          Color.lerp(
            FilmColors.plate,
            FilmColors.shade,
            0.75,
          )!.withValues(alpha: film),
          FilmColors.plate.withValues(alpha: film),
        ],
      ),
  );

  Iterable<(GraphPlacedElement, GraphGlow)> get _glowing sync* {
    for (final placed in graphLayout.paintOrder) {
      final glow = _glowOf(placed.id);
      if (glow == null || !placed.isVisibleIn(viewport.inflate(40))) continue;
      yield (placed, glow);
    }
  }

  /// The light that shines past what glows.
  void _paintGlow(Canvas canvas) {
    for (final (placed, glow) in _glowing) {
      final shows = film * placed.presence * glow.shows * glow.heat;
      final shape = _shapeOf(placed.id, placed.bounds);
      for (final (reach, strength) in const [(30.0, 0.34), (9.0, 0.5)]) {
        canvas.drawPath(
          shape,
          Paint()
            ..color = GraphFilm.lightOf(glow)
                .withValues(alpha: strength * shows)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, reach),
        );
      }
    }
  }

  /// The edge of what glows is denser, as of anything that is not flat.
  void _paintRims(Canvas canvas) {
    for (final (placed, glow) in _glowing) {
      final shows =
          film * placed.presence * glow.shows * (0.25 + 0.75 * glow.heat);
      final shape = _shapeOf(placed.id, placed.bounds);
      canvas
        ..save()
        ..clipPath(shape)
        ..drawPath(
          shape,
          Paint()
            ..color = GraphFilm.lightOf(glow).withValues(alpha: 0.95 * shows)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        )
        ..restore();
    }
  }

  void _paintDots(Canvas canvas, PageDrawing? drawing) {
    final cellSize = graphLayout.data.cellSize;
    final pattern = _dotPattern;
    final spacing = cellSize * pattern.stride;
    final retained = <Offset>[];
    final fading = <Offset>[];
    // They mark the middle of a cell. An element covers whole cells, so none
    // peeks from under its edge, and lines run from one to the next.
    final half = cellSize / 2;
    final uncovered = _uncoveredDots(spacing, half, drawing);
    final sizes = <Offset, double>{};
    final first = (viewport.topLeft - Offset(half, half)) / spacing;
    final last = (viewport.bottomRight - Offset(half, half)) / spacing;
    for (var column = first.dx.ceil(); column <= last.dx; column++) {
      for (var row = first.dy.ceil(); row <= last.dy; row++) {
        final dot = Offset(column * spacing + half, row * spacing + half);
        (column.isEven && row.isEven ? retained : fading).add(dot);
        if (uncovered[(column, row)] case final shows?) sizes[dot] = shows;
      }
    }
    // Dots that are as large as each other are drawn at once.
    const steps = 20;
    int stepOf(Offset dot) {
      final swells = drawing == null
          ? 1.0
          : Landing.dotAt(drawing.groundAt(dot));
      return (swells * (sizes[dot] ?? 1) * steps).round();
    }

    void paintAll(List<Offset> dots, double shows) {
      for (final MapEntry(key: step, value: same)
          in dots.groupListsBy(stepOf).entries) {
        if (step == 0) continue;
        canvas.drawPoints(
          PointMode.points,
          same,
          Paint()
            ..strokeWidth = pattern.radius * 2 * step / steps
            ..strokeCap = StrokeCap.round
            ..color = style.dot.withValues(alpha: style.dot.a * shows),
        );
      }
    }

    paintAll(retained, 1);
    if (pattern.fadingOpacity > 0) paintAll(fading, pattern.fadingOpacity);
    for (final near in hold.value.slots.values.followedBy([?marks.resized])) {
      _paintDotsNear(canvas, near, pattern.radius);
    }
  }

  /// How much of the dots below what lands can be seen, by column and row. Words
  /// only are see-through, so the dots below them stay.
  Map<(int, int), double> _uncoveredDots(
    double spacing,
    double half,
    PageDrawing? drawing,
  ) {
    final uncovered = <(int, int), double>{};
    for (final placed in graphLayout.paintOrder) {
      if (!placed.element.takesFocus || !placed.isVisibleIn(viewport)) continue;
      final shows = min(
        drawing?.uncoveredAt(_carrierOf(placed).topLeft) ?? 1,
        placed.presence < 1 &&
                graphLayout.data.keyedElements.containsKey(placed.id)
            ? Landing.uncoveredAt(placed.presence)
            : 1.0,
      );
      if (shows == 1) continue;
      final first = (placed.bounds.topLeft - Offset(half, half)) / spacing;
      final last = (placed.bounds.bottomRight - Offset(half, half)) / spacing;
      for (var column = first.dx.ceil(); column <= last.dx; column++) {
        for (var row = first.dy.ceil(); row <= last.dy; row++) {
          uncovered.update(
            (column, row),
            (it) => min(it, shows),
            ifAbsent: () => shows,
          );
        }
      }
    }
    return uncovered;
  }

  /// The dots around what a hand holds light up, the nearest ones most, so the
  /// grid shows where it counts.
  void _paintDotsNear(Canvas canvas, Rect area, double radius) {
    final cellSize = graphLayout.data.cellSize;
    final reach = cellSize * 2.6;
    final all = area.inflate(reach);
    final from = all.topLeft / cellSize - const Offset(0.5, 0.5);
    final to = all.bottomRight / cellSize - const Offset(0.5, 0.5);
    final paint = Paint();
    for (var column = from.dx.ceil(); column <= to.dx; column++) {
      for (var row = from.dy.ceil(); row <= to.dy; row++) {
        final at = Offset(column + 0.5, row + 0.5) * cellSize;
        if (area.contains(at)) continue;
        final away =
            at -
            Offset(
              clampDouble(at.dx, area.left, area.right),
              clampDouble(at.dy, area.top, area.bottom),
            );
        final near = clampDouble(1 - away.distance / reach, 0, 1);
        if (near == 0) continue;
        canvas.drawCircle(
          at,
          radius * (1 + near * 0.5),
          paint..color = style.light.withValues(alpha: near),
        );
      }
    }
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

  /// The outline of the element [id] when it is at [bounds].
  Path _shapeOf(GraphIdentifier id, Rect bounds) =>
      graphLayout.placementsById[id]?.element.sketch?.shape.getOuterPath(
        bounds,
      ) ??
      (Path()..addRRect(RRect.fromRectAndRadius(bounds, _corner)));

  void _paintEdges(
    Canvas canvas,
    List<GraphPlacedEdge> edges,
    PageDrawing? drawing,
  ) {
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
      final whole = _fromOutline(placed);
      // It sets off once what it comes from is there.
      final drawn = _drawnOf(placed, drawing);
      if (drawn == 0) continue;
      _paintLine(
        canvas,
        drawn == 1 ? whole : _startOf(whole, drawn),
        color,
        arrow: placed.edge.path == null && drawn == 1,
        width: 2 + lights[placed]! * 0.5,
      );
    }
  }

  /// How much of the way of [line] is drawn.
  double _drawnOf(GraphPlacedEdge line, PageDrawing? drawing) => drawing == null
      ? 1
      : const Interval(
          0.45,
          1,
          curve: Curves.easeInOut,
        ).transform(drawing.risenAt(_carrierOf(line.source).topLeft));

  /// The first [share] of [way].
  List<Offset> _startOf(List<Offset> way, double share) {
    final lengths = [
      for (final (index, corner) in way.skip(1).indexed)
        (corner - way[index]).distance,
    ];
    var left = lengths.sum * share;
    final start = [way.first];
    for (final (index, length) in lengths.indexed) {
      if (length >= left) {
        if (length > 0) {
          start.add(Offset.lerp(way[index], way[index + 1], left / length)!);
        }
        break;
      }
      start.add(way[index + 1]);
      left -= length;
    }
    return start;
  }

  /// The way of [line]. Where the outline of its element steps back from its
  /// side, the line begins under it, so it never hangs loose.
  List<Offset> _fromOutline(GraphPlacedEdge line) {
    final [start, ...rest] = line.path;
    if (rest.isEmpty ||
        line.source.element.sketch == null ||
        (line.source.bounds.center - start).dy.abs() < 1) {
      return line.path;
    }
    final way = rest.first - start;
    if (way.distance == 0) return line.path;
    return [start - way / way.distance * _under, ...rest];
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
    final (:way, :head) = arrowedLine(corners, pixel: _pixel);
    if (head == null) {
      canvas.drawPath(roundedPath(corners, radius: 12), paint);
      return;
    }
    canvas
      ..drawPath(
        roundedPath(way, radius: 12),
        paint..strokeCap = StrokeCap.butt,
      )
      ..drawPath(
        head,
        Paint()
          ..color = color
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
  }

  double _opennessOf(GraphIdentifier id) {
    double open(GraphLight by) => by.open?.contains(id) ?? true ? 1 : 0.32;
    // On the film it is a shade already.
    return max(film, lerpDouble(open(lightBefore), open(light), turned)!);
  }

  void _paintSketches(Canvas canvas, PageDrawing? drawing) {
    for (final placed in graphLayout.paintOrder) {
      final sketch = placed.element.sketch;
      if (sketch == null || placed.element.carries) continue;
      if (!placed.isVisibleIn(viewport)) continue;
      final mounted = visibleIds.contains(placed.id);
      if (mounted && detail == 1) continue;
      final shows =
          placed.presence * _opennessOf(placed.id) * _shownAt(placed, drawing);
      final shape = _shapeOf(placed.id, placed.bounds);
      canvas.save();
      if (drawing != null) {
        final landing = Landing.at(_risenOf(placed, drawing));
        canvas.transform(landing.onto(_carrierOf(placed)).storage);
      }
      final glow = _glowOf(placed.id);
      final (low, high) = GraphFilm.of(glow);
      final ground = Color.lerp(sketch.ground, low, film)!;
      final ink = Color.lerp(sketch.ink, high, film)!;
      if (light.selected.contains(placed.id)) {
        canvas.drawPath(
          shape,
          Paint()
            ..color = style.light.withValues(alpha: shows)
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(5, 4 * _pixel),
        );
      }
      canvas.drawPath(
        shape,
        Paint()..color = ground.withValues(alpha: ground.a * shows),
      );
      final room = placed.bounds.width - 24;
      final readable = clampDouble((scale - 0.34) / 0.03, 0, 1);
      if (room >= 40 && readable > 0) {
        _paintLabel(
          canvas,
          sketch,
          placed.bounds,
          _word(sketch.label, _far, room, 600, ink),
          shows * readable,
        );
      }
      canvas.restore();
    }
  }

  /// The place of what [placed] stands in, or its own.
  Rect _carrierOf(GraphPlacedElement placed) =>
      graphLayout.carrierOf(placed)?.bounds ?? placed.bounds;

  /// How far [placed] is in its turn while the page arrives.
  double _risenOf(GraphPlacedElement placed, PageDrawing drawing) =>
      drawing.risenAt(_carrierOf(placed).topLeft);

  /// How much of [placed] is there while the page arrives.
  double _shownAt(GraphPlacedElement placed, PageDrawing? drawing) =>
      drawing == null ? 1 : Landing.at(_risenOf(placed, drawing)).shown;

  /// Its name grows from where it is on the element to all of its room, and
  /// back, so it is one name all the way.
  void _paintLabel(
    Canvas canvas,
    GraphSketch sketch,
    Rect bounds,
    TextPainter words,
    double shows,
  ) {
    final grown = Curves.easeInOutCubic.transform(
      clampDouble((0.9 - detail) / 0.9, 0, 1),
    );
    final size = lerpDouble(sketch.labelSize / _far, 1, grown)!;
    final from = bounds.topLeft + sketch.labelAt;
    final to = bounds.center - Offset(words.width / 2, 0);
    canvas
      ..save()
      ..translate(
        lerpDouble(from.dx, to.dx, grown)!,
        lerpDouble(from.dy, to.dy, grown)!,
      )
      ..scale(size);
    _paintWords(canvas, words, Offset(0, -words.height / 2), shows);
    canvas.restore();
  }

  void _paintEach(
    PaintingContext context,
    Offset offset,
    bool Function(GraphPlacedElement) which,
  ) {
    var child = firstChild;
    while (child != null) {
      final parentData = child.parentData! as GraphSurfaceParentData;
      if (which(parentData.placed!)) {
        final openness = _opennessOf(parentData.placed!.id);
        final at = parentData.offset + offset;
        final shown = child;
        if (film > 0) {
          final (low, high) = GraphFilm.of(_glowOf(parentData.placed!.id));
          context.pushColorFilter(
            at,
            GraphFilm.filter(
              low,
              high,
              film,
              card: parentData.placed!.element.sketch?.ground,
            ),
            (context, at) => context.paintChild(shown, at),
          );
        } else if (openness == 1) {
          context.paintChild(child, at);
        } else {
          context.pushOpacity(
            at,
            (openness * 255).round(),
            (context, at) => context.paintChild(shown, at),
          );
        }
      }
      child = parentData.nextSibling;
    }
  }

  void _paintChildren(PaintingContext context, Offset offset) {
    void each(
      PaintingContext context,
      bool Function(GraphPlacedElement) which,
    ) => _paintEach(
      context,
      offset,
      (placed) => !placed.element.carries && which(placed),
    );

    final held = graphLayout.movingIds;
    each(
      context,
      (placed) =>
          (placed.element.sketch == null || detail == 1) &&
          !held.contains(placed.id),
    );
    // The sketch below has the same ground, so only what is on it goes, and is
    // gone before the name has grown over it.
    final shown = clampDouble(detail * 1.8 - 0.8, 0, 1);
    if (detail > 0 && detail < 1) {
      _children.layer = context.pushOpacity(
        offset,
        (shown * 255).round(),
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
      if (placed == null || !placed.element.blocks) continue;
      context.canvas.drawPath(
        _shapeOf(id, placed.bounds.shift(ShapeShadow.falls)),
        ShapeShadow.paintOf(style.shadow),
      );
    }
    context.canvas.restore();
    each(context, (placed) => detail > 0 && held.contains(placed.id));
  }

  void _paintLabels(
    Canvas canvas,
    List<GraphPlacedEdge> edges,
    PageDrawing? drawing,
  ) {
    final readable = clampDouble((scale - 0.5) / 0.12, 0, 1);
    if (readable == 0) return;
    final any = light.lightsAny(edges);
    TextPainter wordsOf(String label) => _word(label, 12, 120, 600);
    final places = _labels.place(
      graphLayout.glides ? edges : graphLayout.edges,
      graphLayout.paintOrder
          .where((placed) => placed.element.blocks)
          .map((placed) => placed.bounds),
      measure: (label) => wordsOf(label).size,
    );
    for (final placed in edges) {
      final area = places[placed];
      if (area == null) continue;
      // The line has to get there first.
      final drawn = const Interval(0.5, 1).transform(_drawnOf(placed, drawing));
      final shows =
          placed.presence *
          readable *
          drawn *
          (any && !light.lights(placed.edge) ? 0.45 : 1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(area, const Radius.circular(6)),
        Paint()..color = style.ground.withValues(alpha: 0.8 * readable * drawn),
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
  void _paintNames(Canvas canvas, PageDrawing? drawing) {
    final shows = 1 - clampDouble((scale - 0.3) / 0.06, 0, 1);
    if (shows == 0) return;
    Rect aboveOf(GraphPlacedElement placed, TextPainter words) => Rect.fromLTWH(
      placed.bounds.left,
      placed.bounds.top - (words.height + 4) * _pixel,
      words.width * _pixel,
      words.height * _pixel,
    );
    // The one a person looks at has all of its name, and the others make room.
    final pointed = graphLayout.placementsById[marks.pointed];
    final whole = pointed?.element.sketch == null
        ? null
        : _word(pointed!.element.sketch!.label, 12, 320, 600);
    final taken = [
      if (whole != null) aboveOf(pointed!, whole),
      for (final (_, _, area) in _groundTitles()) area,
    ];
    bool free(Rect area) => !taken.any(area.inflate(4 * _pixel).overlaps);
    for (final placed in graphLayout.landmarks) {
      if (placed.id == marks.pointed) continue;
      final label = placed.element.sketch!.label;
      var words = _word(label, 12, 180, 600);
      var area = _abovePlaced(aboveOf(placed, words));
      if (!free(area)) {
        // Between others it takes the room there is.
        final wide = aboveOf(placed, words);
        final end = graphLayout.paintOrder
            .where((placed) => !placed.element.carries)
            .map((placed) => placed.bounds)
            .followedBy(taken)
            .where(wide.overlaps)
            .map((other) => other.left)
            .fold(wide.right, min);
        final room = (end - wide.left) / _pixel - 4;
        if (room < 48) continue;
        // In steps, so a zoom does not cut it again in every frame.
        words = _word(label, 12, (room / 8).floorToDouble() * 8, 600);
        area = aboveOf(placed, words);
        if (!free(area)) continue;
      }
      if (!area.overlaps(viewport)) continue;
      taken.add(area);
      // On the film only the way that glows is told out loud.
      final quiet = film * 0.55 * (1 - (_glowOf(placed.id)?.shows ?? 0));
      _paintName(
        canvas,
        words,
        area,
        shows * _shownAt(placed, drawing) * (1 - quiet),
        ground: 0.85,
      );
    }
    if (whole != null) {
      _paintName(canvas, whole, taken.first, shows, ground: 1);
    }
  }

  /// What calls for a look has a dot that never gets too small to see. Its
  /// card tells about it, which answers a pointer from afar too.
  void _paintCalls(Canvas canvas, PageDrawing? drawing) {
    double showsOf(GraphPlacedElement placed) =>
        placed.presence *
        _opennessOf(placed.id) *
        _shownAt(placed, drawing) *
        (visibleIds.contains(placed.id) ? 1 - detail : 1);
    final radius = max(GraphSketch.markRadius, 8 * _pixel);
    for (final placed in graphLayout.paintOrder) {
      final mark = placed.element.sketch?.mark;
      if (mark == null) continue;
      if (!placed.isVisibleIn(viewport.inflate(radius))) continue;
      final shows = showsOf(placed);
      if (shows <= 0) continue;
      ProblemSign.paint(
        canvas,
        placed.bounds.topRight + GraphSketch.markAt,
        radius,
        color: mark,
        shadow: style.shadow,
        shows: shows,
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
          .where((placed) => !placed.element.carries)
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
    for (final id in marks.touched) {
      final touched = graphLayout.placementsById[id];
      if (touched == null) continue;
      canvas.drawPath(_shapeOf(id, touched.bounds.inflate(2)), ring);
    }
    if (marks.draft case final corners?) {
      _paintLine(canvas, corners, style.light, arrow: true, width: 2.5);
    }
  }

  TextPainter _word(
    String text,
    double size,
    double room,
    double weight, [
    Color? ink,
  ]) => _words[(text, size, room, weight, ink)] ??= _cutWord(
    text,
    size,
    room,
    weight,
    ink,
  );

  TextPainter _cutWord(
    String text,
    double size,
    double room,
    double weight,
    Color? ink,
  ) {
    final shown = text.shortened((shown) {
      final words = _line(shown, size, weight)..layout();
      final fits = words.width <= room;
      words.dispose();
      return fits;
    });
    return _line(shown, size, weight, ink)..layout(maxWidth: room);
  }

  TextPainter _line(String text, double size, double weight, [Color? ink]) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: style.label.copyWith(
            fontSize: size,
            color: ink,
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
