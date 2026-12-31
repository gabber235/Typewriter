import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// One line around everything that [root] paints, in the coordinates of [root].
///
/// It reads what is laid out and never paints it, so a thing that is tilted,
/// fanned out or seen in perspective needs to know nothing about it. A thing
/// without one shape of its own, such as a line of text, or a card with words
/// below it, gets its whole box with corners of [radius].
Path paintedShapeOf(RenderBox root, {double radius = 10}) {
  final box = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        Offset.zero & root.size,
        Radius.circular(radius),
      ).scaleRadii(),
    );
  var shape = Path();
  final words = <Offset>[];
  Rect? last;

  void addPoints(Matrix4 at, Iterable<Offset> points, Rect? within) {
    final corners = [
      for (final point in points) MatrixUtils.transformPoint(at, point),
    ];
    if (corners.any((point) => !point.isFinite)) return;
    if (corners.every(shape.contains)) return;
    var piece = Path()..addPolygon(corners, true);
    if (within != null && !corners.every(within.inflate(0.5).contains)) {
      piece = Path.combine(
        PathOperation.intersect,
        piece,
        Path()..addRect(within),
      );
    }
    shape = Path.combine(PathOperation.union, shape, piece);
    final bounds = piece.getBounds();
    if (last case final before?) {
      final gap = _narrowGap(before, bounds);
      if (gap != null) {
        shape = Path.combine(PathOperation.union, shape, Path()..addRect(gap));
      }
    }
    last = bounds;
  }

  void add(Matrix4 at, RRect part, Rect? within) =>
      addPoints(at, _pointsOf(part), within);

  void walk(RenderObject node, Matrix4 at, Rect? within) {
    if (node is RenderBox && !node.hasSize) return;
    if (node is RenderOffstage && node.offstage) return;
    if (node is RenderOpacity && node.opacity == 0) return;
    if (node is RenderAnimatedOpacity && node.opacity.value == 0) return;
    switch (node) {
      case RenderBone(:final radius):
        add(
          at,
          RRect.fromRectAndRadius(
            Offset.zero & node.size,
            Radius.circular(radius),
          ),
          within,
        );
      case RenderParagraph(:final size):
        words.add(MatrixUtils.transformPoint(at, size.center(Offset.zero)));
      case RenderClipPath(clipper: final clipper?):
        // Whatever is inside, no more than this shows.
        final outline = clipper.getClip(node.size).transform(at.storage);
        shape = Path.combine(PathOperation.union, shape, outline);
        return;
      case RenderImage(:final size):
        add(at, RRect.fromRectXY(Offset.zero & size, 0, 0), within);
      case RenderDecoratedBox(
            decoration: ShapeDecoration(:final shape, :final color?),
            :final configuration,
          )
          when color.a > 0.02 && !_isRoundBox(shape):
        final outline = shape.getOuterPath(
          Offset.zero & node.size,
          textDirection: configuration.textDirection,
        );
        addPoints(at, _pointsAlong(outline), within);
      case RenderBox():
        if (groundOf(node) case (:final shape, :final color)?
            when color.a > 0.02) {
          add(at, shape, within);
        }
      default:
    }
    node.visitChildren((child) {
      if (!node.paintsChild(child)) return;
      final place = at.clone();
      node.applyPaintTransform(child, place);
      final clip = node.describeApproximatePaintClip(child);
      final seen = clip == null ? null : MatrixUtils.transformRect(at, clip);
      walk(
        child,
        place,
        seen == null ? within : within?.intersect(seen) ?? seen,
      );
    });
  }

  walk(root, Matrix4.identity(), null);
  final lines = shape.computeMetrics().toList();
  if (lines.isEmpty || !words.every(shape.contains)) return box;
  if (lines.length == 1) return shape;
  // A hole gets no line of its own, and pieces that lie apart are no shape.
  final whole = shape.getBounds();
  final outer = lines
      .map((line) => line.extractPath(0, line.length)..close())
      .where((line) => _isAround(line.getBounds(), whole))
      .firstOrNull;
  return outer ?? box;
}

/// The room between two parts beside each other that is too narrow for a line
/// to go in and out of.
Rect? _narrowGap(Rect before, Rect next) {
  const narrow = 6;
  final (left, right) = before.left <= next.left
      ? (before, next)
      : (next, before);
  final top = max(before.top, next.top);
  final bottom = min(before.bottom, next.bottom);
  final width = right.left - left.right;
  if (width <= 0 || width > narrow || bottom <= top) return null;
  return Rect.fromLTRB(left.right - 0.5, top, right.left + 0.5, bottom);
}

bool _isAround(Rect line, Rect whole) =>
    line.inflate(0.5).contains(whole.topLeft) &&
    line.inflate(0.5).contains(whole.bottomRight);

/// Whether [groundOf] tells all there is to [shape].
bool _isRoundBox(ShapeBorder shape) =>
    shape is RoundedRectangleBorder ||
    shape is CircleBorder ||
    shape is StadiumBorder;

Iterable<Offset> _pointsAlong(Path line) sync* {
  for (final part in line.computeMetrics()) {
    final steps = max(3, (part.length / 1.5).ceil());
    for (var step = 0; step < steps; step++) {
      if (part.getTangentForOffset(part.length * step / steps)
          case final place?) {
        yield place.position;
      }
    }
  }
}

/// Points along [shape], close enough together to look round.
///
/// A path that is seen in perspective has no curves any more, points have.
Iterable<Offset> _pointsOf(RRect shape) sync* {
  Iterable<Offset> corner(Offset middle, Radius radius, double from) sync* {
    final steps = max(1, (max(radius.x, radius.y) / 1.5).ceil());
    for (var step = 0; step <= steps; step++) {
      final angle = from + pi / 2 * step / steps;
      yield middle + Offset(cos(angle) * radius.x, sin(angle) * radius.y);
    }
  }

  final RRect(:tlRadius, :trRadius, :brRadius, :blRadius) = shape.scaleRadii();
  yield* corner(
    Offset(shape.left + tlRadius.x, shape.top + tlRadius.y),
    tlRadius,
    pi,
  );
  yield* corner(
    Offset(shape.right - trRadius.x, shape.top + trRadius.y),
    trRadius,
    -pi / 2,
  );
  yield* corner(
    Offset(shape.right - brRadius.x, shape.bottom - brRadius.y),
    brRadius,
    0,
  );
  yield* corner(
    Offset(shape.left + blRadius.x, shape.bottom - blRadius.y),
    blRadius,
    pi / 2,
  );
}

/// Holds what a line belongs around, and knows when any of it looks different.
///
/// A part of it that is painted on its own, such as one that fades, never tells
/// what is painted around it. Its layer is put together again all the same.
class _Followed extends OffsetLayer {
  bool _moved = true;

  /// Whether it looks different since this was asked the last time.
  bool takeMoved() {
    final moved = _moved;
    _moved = false;
    return moved;
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    _moved = true;
    super.addToScene(builder);
  }
}

/// A drawing on top of [followed] that is made again with every move of it.
class _Following extends Layer {
  _Following(this.followed);

  final _Followed followed;

  void Function(Canvas canvas)? _draw;
  void drawWith(void Function(Canvas canvas) value) {
    _draw = value;
    _forget();
    markNeedsAddToScene();
  }

  ui.Picture? _picture;

  void _forget() {
    _picture?.dispose();
    _picture = null;
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (followed.takeMoved()) _forget();
    builder.addPicture(Offset.zero, _picture ??= _drawn());
  }

  ui.Picture _drawn() {
    final recorder = ui.PictureRecorder();
    _draw?.call(Canvas(recorder));
    return recorder.endRecording();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }
}

/// Something that stands at a place of [followed], and moves with it.
class _Placed extends ContainerLayer {
  _Placed(this.followed);

  final _Followed followed;

  Offset Function()? _where;
  void placeWith(Offset Function() value) {
    _where = value;
    _place = null;
    markNeedsAddToScene();
  }

  Offset? _place;

  // It keeps no layer of the engine, or it would stay where that one is.
  @override
  void addToScene(ui.SceneBuilder builder) {
    if (followed.takeMoved()) _place = null;
    final Offset(:dx, :dy) = _place ??= _where?.call() ?? Offset.zero;
    builder.pushOffset(dx, dy);
    addChildrenToScene(builder);
    builder.pop();
  }
}

/// A box whose child has a line around it that follows every move of it.
abstract class _RenderFollowed extends RenderProxyBox {
  final _followed = LayerHandle<_Followed>();
  final _line = LayerHandle<_Following>();

  /// Whether there is a line now. Call [followsChanged] when it changes.
  bool get follows;

  void drawLine(Canvas canvas, Offset offset);

  void paintFollowed(PaintingContext context, Offset offset) =>
      super.paint(context, offset);

  void followsChanged() {
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => follows && child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!alwaysNeedsCompositing) {
      _line.layer = null;
      _followed.layer = null;
      return super.paint(context, offset);
    }
    final followed = _followed.layer ??= _Followed();
    context
      ..pushLayer(followed, paintFollowed, offset)
      ..addLayer(
        (_line.layer ??= _Following(followed))
          ..drawWith((canvas) => drawLine(canvas, offset)),
      );
  }

  @override
  void dispose() {
    _line.layer = null;
    _followed.layer = null;
    super.dispose();
  }
}

/// Draws the focus ring close around whatever [child] looks like.
///
/// It takes no room and follows [child] while that moves, tilts or opens. Use
/// it for anything that stands free. In a tight list, where a ring around one
/// row would lie on the next, use a [FocusHighlight].
class ShapeRing extends HookWidget {
  const ShapeRing({
    required this.shown,
    required this.child,
    this.radius = 10,
    super.key,
  });

  final bool shown;
  final Widget child;

  /// The corners around a [child] that has no shape of its own.
  final double radius;

  /// How far the ring reaches out of its child.
  static const reach = _gap + _width;
  static const _gap = 2.0;
  static const _width = 2.0;

  @override
  Widget build(BuildContext context) {
    final on = shown && !context.isMobile;
    final still = MediaQuery.disableAnimationsOf(context);
    final grown = useAnimationController(
      duration: const Duration(milliseconds: 160),
      initialValue: on ? 1 : 0,
    );
    useEffect(() {
      if (still) {
        grown.value = on ? 1 : 0;
      } else {
        unawaited(on ? grown.forward() : grown.reverse());
      }
      return null;
    }, [on, still]);
    return _PaintedRing(
      grown: grown,
      color: context.colors.focusRing,
      radius: radius,
      child: child,
    );
  }
}

class _PaintedRing extends SingleChildRenderObjectWidget {
  const _PaintedRing({
    required this.grown,
    required this.color,
    required this.radius,
    required super.child,
  });

  final Animation<double> grown;
  final Color color;
  final double radius;

  @override
  RenderShapeRing createRenderObject(BuildContext context) =>
      RenderShapeRing(grown: grown, color: color, radius: radius);

  @override
  void updateRenderObject(BuildContext context, RenderShapeRing renderObject) =>
      renderObject
        ..grown = grown
        ..color = color
        ..radius = radius;
}

/// Paints its child, and the ring of a [ShapeRing] around it.
class RenderShapeRing extends _RenderFollowed {
  RenderShapeRing({
    required this._grown,
    required this._color,
    required this._radius,
  });

  Animation<double> _grown;
  Animation<double> get grown => _grown;
  set grown(Animation<double> value) {
    if (value == _grown) return;
    if (attached) {
      _grown.removeListener(_grew);
      value.addListener(_grew);
    }
    _grown = value;
    _grew();
  }

  bool _shows = false;

  @override
  bool get follows => _shows;

  void _grew() {
    final shows = !_grown.isDismissed;
    if (shows == _shows) return markNeedsPaint();
    _shows = shows;
    followsChanged();
  }

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  double _radius;
  double get radius => _radius;
  set radius(double value) {
    if (value == _radius) return;
    _radius = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _grown.addListener(_grew);
    _grew();
  }

  @override
  void detach() {
    _grown.removeListener(_grew);
    super.detach();
  }

  @override
  void drawLine(Canvas canvas, Offset offset) {
    final shape = paintedShapeOf(child!, radius: _radius).shift(offset);
    final out = Curves.easeOut.transform(_grown.value);
    final gap = ShapeRing._gap * out;
    Paint line(double reach) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = reach * 2;
    // What lies below shows through the gap, whatever it is.
    canvas
      ..saveLayer(shape.getBounds().inflate(ShapeRing.reach + 1), Paint())
      ..drawPath(
        shape,
        line(gap + ShapeRing._width)
          ..color = _color.withValues(alpha: _color.a * out),
      )
      ..drawPath(shape, line(gap)..blendMode = BlendMode.clear)
      ..drawPath(shape, Paint()..blendMode = BlendMode.clear)
      ..restore();
  }
}

/// Takes [child] away while it is [gone] and leaves a dashed line of its real
/// shape in its place, such as for a card a person holds.
class ShapeLeftBehind extends SingleChildRenderObjectWidget {
  const ShapeLeftBehind({required this.gone, required super.child, super.key});

  final bool gone;

  @override
  RenderShapeLeftBehind createRenderObject(BuildContext context) =>
      RenderShapeLeftBehind(gone: gone, color: _colorOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderShapeLeftBehind renderObject,
  ) => renderObject
    ..gone = gone
    ..color = _colorOf(context);

  Color _colorOf(BuildContext context) =>
      context.colors.contentSecondary.withValues(alpha: 0.7);
}

/// Paints its child, or only a dashed line around the shape of it.
class RenderShapeLeftBehind extends _RenderFollowed {
  RenderShapeLeftBehind({required this._gone, required this._color});

  bool _gone;
  bool get gone => _gone;
  set gone(bool value) {
    if (value == _gone) return;
    _gone = value;
    followsChanged();
  }

  @override
  bool get follows => _gone;

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  static const _dash = 7.0;
  static const _space = 5.0;

  final _unseen = LayerHandle<OpacityLayer>();

  // Out of sight, but there, so that the line knows how it moves.
  @override
  void paintFollowed(PaintingContext context, Offset offset) =>
      _unseen.layer = context.pushOpacity(
        offset,
        0,
        super.paintFollowed,
        oldLayer: _unseen.layer,
      );

  @override
  void dispose() {
    _unseen.layer = null;
    super.dispose();
  }

  @override
  void drawLine(Canvas canvas, Offset offset) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5
      ..color = _color;
    for (final line in paintedShapeOf(child!).shift(offset).computeMetrics()) {
      // Whole dashes only, so that the line closes without a seam.
      final step = line.length / (line.length / (_dash + _space)).round();
      for (var at = 0.0; at < line.length - 0.1; at += step) {
        canvas.drawPath(line.extractPath(at, at + _dash), paint);
      }
    }
  }
}

/// Casts the shadow of something held above the page below whatever [child]
/// looks like. A canvas gives what a person moves on it the same one.
class ShapeShadow extends SingleChildRenderObjectWidget {
  const ShapeShadow({required super.child, super.key});

  static Paint paintOf(Color shadow) => Paint()
    ..color = shadow.withValues(alpha: 0.24)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);

  /// How far below it the shadow falls.
  static const falls = Offset(0, 8);

  @override
  RenderShapeShadow createRenderObject(BuildContext context) =>
      RenderShapeShadow(context.colors.shadow);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderShapeShadow renderObject,
  ) => renderObject.color = context.colors.shadow;
}

/// Paints its child and the shadow of a [ShapeShadow] below it.
class RenderShapeShadow extends RenderProxyBox {
  RenderShapeShadow(this._color);

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child case final child?) {
      context.canvas.drawPath(
        paintedShapeOf(child).shift(offset + ShapeShadow.falls),
        ShapeShadow.paintOf(_color),
      );
    }
    super.paint(context, offset);
  }
}

/// Puts [mark] on the bottom end corner of whatever [child] looks like, and
/// lets it reach out a little.
class ShapeMark extends SlottedMultiChildRenderObjectWidget<bool, RenderBox> {
  const ShapeMark({required this.mark, required this.child, super.key});

  final Widget mark;
  final Widget child;

  @override
  Iterable<bool> get slots => const [false, true];

  @override
  Widget childForSlot(bool isMark) => isMark ? mark : child;

  @override
  RenderShapeMark createRenderObject(BuildContext context) =>
      RenderShapeMark(direction: Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderShapeMark renderObject) =>
      renderObject.direction = Directionality.of(context);
}

/// Lays out as its child, and paints the mark of a [ShapeMark] on top.
class RenderShapeMark extends RenderBox
    with SlottedContainerRenderObjectMixin<bool, RenderBox> {
  RenderShapeMark({required this._direction});

  TextDirection _direction;
  TextDirection get direction => _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsPaint();
  }

  static const _reach = 6.0;

  RenderBox get _child => childForSlot(false)!;
  RenderBox get _mark => childForSlot(true)!;

  /// Only known once everything has its size, and follows a child that moves.
  Offset get _place {
    final shape = paintedShapeOf(_child).getBounds();
    return Offset(switch (_direction) {
      TextDirection.ltr => shape.right + _reach - _mark.size.width,
      TextDirection.rtl => shape.left - _reach,
    }, shape.bottom - _mark.size.height);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _child.getMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _child.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _child.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _child.getMaxIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _child.getDryLayout(constraints);

  @override
  void performLayout() {
    _child.layout(constraints, parentUsesSize: true);
    size = _child.size;
    _mark.layout(BoxConstraints.loose(size), parentUsesSize: true);
    if (_marked == _mark.size.isEmpty) {
      _marked = !_marked;
      markNeedsCompositingBitsUpdate();
    }
  }

  bool _marked = false;

  final _followed = LayerHandle<_Followed>();
  final _placed = LayerHandle<_Placed>();

  @override
  bool get alwaysNeedsCompositing => _marked;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_marked) {
      _placed.layer = null;
      _followed.layer = null;
      return context.paintChild(_child, offset);
    }
    final followed = _followed.layer ??= _Followed();
    context
      ..pushLayer(
        followed,
        (context, offset) => context.paintChild(_child, offset),
        offset,
      )
      ..pushLayer(
        (_placed.layer ??= _Placed(followed))..placeWith(() => offset + _place),
        (context, offset) => context.paintChild(_mark, offset),
        Offset.zero,
      );
  }

  @override
  void dispose() {
    _placed.layer = null;
    _followed.layer = null;
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (child != _mark || _mark.size.isEmpty) return;
    final Offset(:dx, :dy) = _place;
    transform.translateByDouble(dx, dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final onMark =
        !_mark.size.isEmpty &&
        result.addWithPaintOffset(
          offset: _place,
          position: position,
          hitTest: (result, at) => _mark.hitTest(result, position: at),
        );
    return onMark || _child.hitTest(result, position: position);
  }
}
