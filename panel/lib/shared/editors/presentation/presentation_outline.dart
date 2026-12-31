import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The outline a container has: the steps of its top and bottom from [shape],
/// and at its ends a corner, or the end that tells the part it plays in a
/// chain.
///
/// It is drawn as one line for the box it gets, so the ground, the shadow, the
/// ring, the clip and the sketch from far away all follow the same outline.
class PresentationOutline extends OutlinedBorder {
  const PresentationOutline({
    this.shape,
    this.radius = 10,
    this.flow = ResourceFlow.goesOn,
    super.side,
  });

  /// A plain box when it is null.
  final skir.PresentationShape? shape;
  final double radius;

  /// Round where a chain begins, pointed where one of several ways is chosen.
  final ResourceFlow flow;

  static const _roundest = 25.0;

  /// An edge never comes further into a low box than this share of its height,
  /// so what it holds keeps its room.
  static const _deepest = 0.3;

  Path _path(Rect rect, TextDirection? textDirection) {
    final path = _draw(rect);
    if (textDirection != TextDirection.rtl) return path;
    return path.transform(
      (Matrix4.translationValues(
        rect.left + rect.right,
        0,
        0,
      )..scaleByDouble(-1, 1, 1, 1)).storage,
    );
  }

  Path _draw(Rect rect) {
    final Rect(:left, :top, :right, :bottom, :width, :height) = rect;
    if (width <= 0 || height <= 0) return Path()..addRect(rect);
    final corner = min(radius, min(width, height) / 2);
    final start = flow == ResourceFlow.begins
        ? min(_roundest, min(width, height) / 2)
        : corner;
    final point = flow == ResourceFlow.chooses ? pointedOn(rect.size) : 0.0;
    // Rounds the point, less so where there is little room for it.
    final soft = min(point / 14, height / 24).clamp(0.0, 1.0);
    final end = point > 0 ? point + 5 * soft : corner;
    final above = _EdgeLine.of(shape?.top, width, height * _deepest)
      ..keep(start, width - end);
    final below = _EdgeLine.of(shape?.bottom, width, height * _deepest)
      ..keep(start, width - end);

    Offset onTop(Offset at) => Offset(left + at.dx, top + at.dy);
    Offset onBottom(Offset at) => Offset(left + at.dx, bottom - at.dy);

    final path = Path()..moveTo(left + start, top + above.first);
    for (final piece in above.pieces) {
      piece.draw(path, onTop);
    }
    final (high, low) = (top + above.last, bottom - below.last);
    path.lineTo(right - end, high);
    if (point > 0) {
      final reach = 5 * soft;
      final upper = Offset(right - point, high + above.slopeOut * reach);
      final lower = Offset(right - point, low - below.slopeOut * reach);
      final tip = Offset(right, (upper.dy + lower.dy) / 2);
      Offset toward(Offset from, Offset to, double far) =>
          from + Offset.fromDirection((to - from).direction, far);
      void around(Offset turn, Offset to) =>
          path.quadraticBezierTo(turn.dx, turn.dy, to.dx, to.dy);
      around(upper, toward(upper, tip, reach));
      final before = toward(tip, upper, 3.4 * soft);
      path.lineTo(before.dx, before.dy);
      around(tip, toward(tip, lower, 3.4 * soft));
      final after = toward(lower, tip, reach);
      path.lineTo(after.dx, after.dy);
      around(lower, Offset(right - end, low));
    } else {
      final middle = (high + low) / 2;
      final upper = _Corner(
        end,
        room: middle - high,
        depth: above.last,
        slope: above.slopeOut,
      );
      final lower = _Corner(
        end,
        room: low - middle,
        depth: below.last,
        slope: below.slopeOut,
      );
      upper.draw(
        path,
        around: Offset(right, high + upper.turn),
        to: Offset(right, high + upper.tall),
      );
      path.lineTo(right, low - lower.tall);
      lower.draw(
        path,
        around: Offset(right, low - lower.turn),
        to: Offset(right - end, low),
      );
    }
    for (final piece in below.pieces.reversed) {
      piece.reversed.draw(path, onBottom);
    }
    final (over, under) = (top + above.first, bottom - below.first);
    final middle = (over + under) / 2;
    final upper = _Corner(
      start,
      room: middle - over,
      depth: above.first,
      slope: -above.slopeIn,
    );
    final lower = _Corner(
      start,
      room: under - middle,
      depth: below.first,
      slope: -below.slopeIn,
    );
    path.lineTo(left + start, under);
    lower.draw(
      path,
      around: Offset(left, under - lower.turn),
      to: Offset(left, under - lower.tall),
    );
    path.lineTo(left, over + upper.tall);
    upper.draw(
      path,
      around: Offset(left, over + upper.turn),
      to: Offset(left + start, over),
    );
    return path..close();
  }

  /// How much of the end of a box of [size] narrows to a point: because it
  /// chooses between ways, because its edges slant there, or both. What is
  /// slanted anyway becomes the point as a whole.
  double pointedOn(Size size) {
    final slanted = max(
      _EdgeLine.slantOf(shape?.top, size.width),
      _EdgeLine.slantOf(shape?.bottom, size.width),
    );
    return flow == ResourceFlow.chooses
        ? max(min(14, size.width / 6), min(slanted, size.width / 3))
        : slanted;
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect, textDirection);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(side.strokeInset), textDirection);

  /// Draws [side] along the outline itself. The outline of a larger or smaller
  /// box has its steps at another place.
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.color.a == 0) return;
    final path = _path(rect, textDirection);
    final stroke = side.toPaint()..strokeJoin = StrokeJoin.round;
    if (side.strokeAlign == BorderSide.strokeAlignCenter) {
      canvas.drawPath(path, stroke);
      return;
    }
    // One side of a line twice as wide.
    final kept = side.strokeAlign < BorderSide.strokeAlignCenter
        ? path
        : Path.combine(
            PathOperation.difference,
            Path()..addRect(rect.inflate(side.width * 2)),
            path,
          );
    canvas
      ..save()
      ..clipPath(kept)
      ..drawPath(path, stroke..strokeWidth = side.width * 2)
      ..restore();
  }

  bool _isLike(PresentationOutline other) =>
      other.radius == radius && other.flow == flow && other.shape == shape;

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is PresentationOutline && _isLike(a)
      ? copyWith(side: BorderSide.lerp(a.side, side, t))
      : super.lerpFrom(a, t);

  @override
  PresentationOutline copyWith({BorderSide? side}) => PresentationOutline(
    shape: shape,
    radius: radius,
    flow: flow,
    side: side ?? this.side,
  );

  @override
  ShapeBorder scale(double t) => copyWith(side: side.scale(t));

  @override
  bool operator ==(Object other) =>
      other is PresentationOutline && _isLike(other) && other.side == side;

  @override
  int get hashCode => Object.hash(shape, radius, flow, side);
}

/// How an edge goes over into an end of the box: in the direction it already
/// has, so nothing shows where one becomes the other.
class _Corner {
  /// It begins [wide] before the end, at [depth] in the box, where the edge
  /// gets [slope] deeper per pixel toward the end. There is [room] below it.
  factory _Corner(
    double wide, {
    required double room,
    required double depth,
    required double slope,
  }) {
    final turn = (slope * wide).clamp(-depth, room);
    return _Corner._(
      wide,
      turn,
      (turn + wide).clamp(0, room),
      level: slope == 0,
    );
  }

  const _Corner._(this.wide, this.turn, this.tall, {required this.level});

  final double wide;

  /// How much deeper the edge would be at the end of the box.
  final double turn;

  /// How much of the end it takes.
  final double tall;
  final bool level;

  void draw(Path path, {required Offset around, required Offset to}) => level
      ? path.arcToPoint(to, radius: Radius.elliptical(wide, tall))
      : path.quadraticBezierTo(around.dx, around.dy, to.dx, to.dy);
}

/// The steps of one edge laid out over a width: how far along, and how deep
/// into the box.
class _EdgeLine {
  _EdgeLine(this.pieces);

  factory _EdgeLine.of(
    skir.PresentationEdge? edge,
    double width,
    double deepest,
  ) {
    final line = _EdgeLine([]);
    if (edge == null) return line;
    final depth = _depthOf(edge.steps);
    line._add(edge.steps, width, depth > deepest ? deepest / depth : 1);
    return line;
  }

  /// More copies than anyone sees apart, however wide a box is.
  static const _mostCopies = 400;

  List<_EdgePiece> pieces;
  double _along = 0;
  double _depth = 0;

  double get first => pieces.firstOrNull?.from.dy ?? 0;
  double get last => pieces.lastOrNull?.to.dy ?? 0;

  static double _depthOf(Iterable<skir.PresentationEdgeStep> steps) =>
      steps.fold(0, (deepest, step) {
        final depth = switch (step) {
          skir.PresentationEdgeStep_runWrapper(:final value) => value.depth,
          skir.PresentationEdgeStep_biteWrapper(:final value) => value.radius,
          skir.PresentationEdgeStep_repeatWrapper(:final value) => _depthOf(
            value.steps,
          ),
          _ => 0.0,
        };
        return max(deepest, depth);
      });

  /// How long the last step of [edge] slants into a box of [width], if it does.
  static double slantOf(skir.PresentationEdge? edge, double width) {
    final last = _EdgeLine.of(edge, width, double.infinity).pieces.lastOrNull;
    return last is _Line && last.slope > 0 ? last.to.dx - last.from.dx : 0;
  }

  /// Lays [steps] out over [room]. Steps with a length of their own come
  /// first, the others share what is left.
  void _add(
    Iterable<skir.PresentationEdgeStep> steps,
    double room,
    double squeeze,
  ) {
    final fixed = [
      for (final step in steps)
        switch (step) {
          skir.PresentationEdgeStep_runWrapper(:final value) =>
            switch (value.length) {
              skir.PresentationEdgeLength_pixelsWrapper(:final value) => value,
              skir.PresentationEdgeLength_shareWrapper(:final value) => min(
                value.of * room,
                value.atMost ?? double.infinity,
              ),
              _ => null,
            },
          skir.PresentationEdgeStep_biteWrapper(:final value) =>
            value.radius * 2 * squeeze,
          _ => null,
        },
    ];
    final weights = [
      for (final step in steps)
        switch (step) {
          skir.PresentationEdgeStep_runWrapper(:final value) =>
            switch (value.length) {
              skir.PresentationEdgeLength_restWrapper(:final value) => value,
              _ => 0.0,
            },
          skir.PresentationEdgeStep_repeatWrapper() => 1.0,
          _ => 0.0,
        },
    ];
    final taken = fixed.nonNulls.fold(0.0, (sum, length) => sum + length);
    final shrink = taken > room ? room / taken : 1.0;
    final left = max(0.0, room - taken);
    final weight = weights.fold(0.0, (sum, weight) => sum + weight);
    for (final (index, step) in steps.indexed) {
      final length = switch (fixed[index]) {
        final length? => length * shrink,
        null => weight == 0 ? 0.0 : left * weights[index] / weight,
      };
      switch (step) {
        case skir.PresentationEdgeStep_runWrapper(:final value):
          _run(length, value.depth * squeeze, smooth: value.smooth);
        case skir.PresentationEdgeStep_biteWrapper():
          _bite(length);
        case skir.PresentationEdgeStep_repeatWrapper(:final value)
            when value.every > 0:
          final copies = (length / value.every).round().clamp(1, _mostCopies);
          for (var copy = 0; copy < copies; copy++) {
            _add(value.steps, length / copies, squeeze);
          }
        default:
          break;
      }
    }
  }

  void _run(double length, double depth, {required bool smooth}) {
    final from = Offset(_along, _depth);
    _along += length;
    _depth = depth;
    final to = Offset(_along, _depth);
    pieces.add(
      smooth && from.dy != to.dy ? _Curve.between(from, to) : _Line(from, to),
    );
  }

  void _bite(double length) {
    final from = Offset(_along, _depth);
    _along += length;
    pieces.add(_Bite(from, Offset(_along, _depth)));
  }

  /// Leaves out what lies before [start] and after [end], where the ends of
  /// the box have their own line.
  void keep(double start, double end) {
    if (pieces.isEmpty) return;
    pieces = [
      for (final piece in pieces)
        if (piece.to.dx > start && piece.from.dx < end)
          piece.within(start, end),
    ];
    if (pieces.lastOrNull case final piece? when piece.to.dx < end) {
      pieces.add(_Line(piece.to, Offset(end, piece.to.dy)));
    }
    _soften();
  }

  /// How far a bend between two straight steps reaches along both.
  static const _bend = 6.0;

  /// Rounds the places where one straight step goes over into another.
  void _soften() {
    final soft = <_EdgePiece>[];
    for (final piece in pieces) {
      final last = soft.lastOrNull;
      if (last is! _Line || piece is! _Line || last.slope == piece.slope) {
        soft.add(piece);
        continue;
      }
      final before = min(_bend, last.length / 2) / max(last.length, 0.001);
      final after = min(_bend, piece.length / 2) / max(piece.length, 0.001);
      final from = Offset.lerp(last.to, last.from, before)!;
      final to = Offset.lerp(piece.from, piece.to, after)!;
      soft
        ..removeLast()
        ..add(_Line(last.from, from))
        ..add(_Bend(from, piece.from, to))
        ..add(_Line(to, piece.to));
    }
    pieces = soft;
  }

  /// How much deeper it gets per pixel where it starts, and where it ends.
  double get slopeIn => _slope(pieces.firstOrNull);
  double get slopeOut => _slope(pieces.lastOrNull);

  static double _slope(_EdgePiece? piece) =>
      piece is _Line && piece.length > 0 ? piece.slope : 0;
}

sealed class _EdgePiece {
  const _EdgePiece(this.from, this.to);

  final Offset from;
  final Offset to;

  _EdgePiece get reversed;

  /// What of it lies between [start] and [end].
  _EdgePiece within(double start, double end);

  void draw(Path path, Offset Function(Offset) at);
}

class _Line extends _EdgePiece {
  const _Line(super.from, super.to);

  double get length => (to - from).distance;
  double get slope =>
      to.dx == from.dx ? 0 : (to.dy - from.dy) / (to.dx - from.dx);

  @override
  _Line get reversed => _Line(to, from);

  @override
  _Line within(double start, double end) {
    Offset at(double x) => to.dx == from.dx
        ? to
        : Offset.lerp(from, to, (x - from.dx) / (to.dx - from.dx))!;
    return _Line(
      from.dx < start ? at(start) : from,
      to.dx > end ? at(end) : to,
    );
  }

  @override
  void draw(Path path, Offset Function(Offset) at) {
    final (from, to) = (at(this.from), at(this.to));
    path
      ..lineTo(from.dx, from.dy)
      ..lineTo(to.dx, to.dy);
  }
}

/// Where one straight step softly becomes the next, around [turn].
class _Bend extends _EdgePiece {
  const _Bend(super.from, this.turn, super.to);

  final Offset turn;

  @override
  _Bend get reversed => _Bend(to, turn, from);

  @override
  _EdgePiece within(double start, double end) => from.dx < start || to.dx > end
      ? _Line(from, to).within(start, end)
      : this;

  @override
  void draw(Path path, Offset Function(Offset) at) {
    final (from, turn, to) = (at(this.from), at(this.turn), at(this.to));
    path
      ..lineTo(from.dx, from.dy)
      ..quadraticBezierTo(turn.dx, turn.dy, to.dx, to.dy);
  }
}

/// Leaves and arrives along the edge.
class _Curve extends _EdgePiece {
  const _Curve(super.from, this.first, this.second, super.to);

  factory _Curve.between(Offset from, Offset to) {
    final middle = (from.dx + to.dx) / 2;
    return _Curve(from, Offset(middle, from.dy), Offset(middle, to.dy), to);
  }

  final Offset first;
  final Offset second;

  @override
  _Curve get reversed => _Curve(to, second, first, from);

  @override
  _Curve within(double start, double end) {
    var kept = this;
    if (kept.from.dx < start) kept = kept._cut(start).$2;
    if (kept.to.dx > end) kept = kept._cut(end).$1;
    return kept;
  }

  /// The two halves of it at [x].
  (_Curve, _Curve) _cut(double x) {
    var (low, high) = (0.0, 1.0);
    late (_Curve, _Curve) halves;
    for (var step = 0; step < 20; step++) {
      final middle = (low + high) / 2;
      halves = _split(middle);
      if (halves.$1.to.dx < x) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return halves;
  }

  (_Curve, _Curve) _split(double t) {
    Offset between(Offset a, Offset b) => Offset.lerp(a, b, t)!;
    final a = between(from, first);
    final b = between(first, second);
    final c = between(second, to);
    final (ab, bc) = (between(a, b), between(b, c));
    final middle = between(ab, bc);
    return (_Curve(from, a, ab, middle), _Curve(middle, bc, c, to));
  }

  @override
  void draw(Path path, Offset Function(Offset) at) {
    final from = at(this.from);
    final (a, b, to) = (at(first), at(second), at(this.to));
    path
      ..lineTo(from.dx, from.dy)
      ..cubicTo(a.dx, a.dy, b.dx, b.dy, to.dx, to.dy);
  }
}

class _Bite extends _EdgePiece {
  const _Bite(super.from, super.to);

  @override
  _Bite get reversed => _Bite(to, from);

  /// Half a bite would leave a sharp tooth at the end, so there is none.
  @override
  _EdgePiece within(double start, double end) => from.dx < start || to.dx > end
      ? _Line(from, to).within(start, end)
      : this;

  @override
  void draw(Path path, Offset Function(Offset) at) {
    final (from, to) = (at(this.from), at(this.to));
    path
      ..lineTo(from.dx, from.dy)
      ..arcToPoint(
        to,
        radius: Radius.circular((to.dx - from.dx).abs() / 2),
        clockwise: false,
      );
  }
}
