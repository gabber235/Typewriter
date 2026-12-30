import "package:typewriter_panel/typewriter_panel.dart";

/// How far the palette is unfolded below the app bar.
///
/// Everything that moves with the palette reads [height] while it paints, so a
/// frame of the motion neither builds nor lays out the results or the
/// workspace.
final class PaletteFold {
  PaletteFold(TickerProvider vsync) : this._(SteadyTickers(vsync));

  PaletteFold._(TickerProvider vsync)
    : opening = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 360),
        reverseDuration: const Duration(milliseconds: 260),
      ) {
    _room = _PaletteRoom(vsync, () => opening.isCompleted);
  }

  static const curve = Cubic(0.3, 0, 0.1, 1);

  /// From 0, folded into the app bar, to 1, fully open.
  final AnimationController opening;
  late final _PaletteRoom _room;

  late final Listenable motion = Listenable.merge([opening, _room]);

  double get height => opening.value * _room.height;

  void move({required bool open, required bool animate}) {
    if (!animate) {
      opening.value = open ? 1 : 0;
    } else if (open) {
      opening.animateTo(1, curve: curve);
    } else {
      opening.animateBack(0, curve: curve);
    }
  }

  /// Makes room for content of [height].
  void fit(double height, {required bool animate}) =>
      animate ? _room.follow(height) : _room.take(height);

  void dispose() {
    opening.dispose();
    _room.dispose();
  }
}

/// The height the content of the palette has, on its way to the height it
/// needs.
///
/// It keeps its speed when that height changes on the way. Room is made at
/// once and given back a little later, since a search often finds less for a
/// moment and the workspace below would go up and down with every letter.
final class _PaletteRoom extends ChangeNotifier {
  _PaletteRoom(TickerProvider vsync, this._mayShrink) {
    _ticker = vsync.createTicker(_step);
  }

  /// How long less has to be enough before the room shrinks.
  static const _patience = Duration(milliseconds: 280);

  /// How firmly it goes to its goal, which takes about a third of a second.
  static const _firmness = 17.0;

  final bool Function() _mayShrink;
  late final Ticker _ticker;

  double height = 0;
  double _speed = 0;
  double _needed = 0;
  double _goal = 0;
  Duration _last = Duration.zero;
  Duration _spare = Duration.zero;

  void take(double height) {
    _ticker.stop();
    _speed = 0;
    this.height = _needed = _goal = height;
    notifyListeners();
  }

  void follow(double height) {
    if (height == _needed) return;
    _needed = height;
    if (_ticker.isActive) return;
    _last = _spare = Duration.zero;
    unawaited(_ticker.start());
  }

  void _step(Duration elapsed) {
    final passed = elapsed - _last;
    _last = elapsed;
    if (_needed >= _goal) {
      _goal = _needed;
      _spare = Duration.zero;
    } else if (_mayShrink()) {
      _spare += passed;
      if (_spare >= _patience) _goal = _needed;
    }
    final seconds = passed.inMicroseconds / Duration.microsecondsPerSecond;
    final away = height - _goal;
    final pull = _speed + _firmness * away;
    final left = exp(-_firmness * seconds);
    height = _goal + (away + pull * seconds) * left;
    _speed = (_speed - _firmness * pull * seconds) * left;
    if (_goal == _needed && (height - _goal).abs() < 0.3 && _speed.abs() < 8) {
      return take(_goal);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Moves [child] down with [fold], or back up inside a parent that moves down.
///
/// The child keeps its size and stays usable where it is painted.
class PaletteShift extends SingleChildRenderObjectWidget {
  PaletteShift({
    required this.fold,
    required Widget child,
    this.back = false,
    super.key,
  }) : super(child: RepaintBoundary(child: child));

  final PaletteFold fold;
  final bool back;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaletteShift(fold, back: back);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderPaletteShift renderObject,
  ) => renderObject.fold = fold;
}

class _RenderPaletteShift extends RenderProxyBox {
  _RenderPaletteShift(this._fold, {required this.back});

  final bool back;

  PaletteFold _fold;
  PaletteFold get fold => _fold;
  set fold(PaletteFold fold) {
    if (identical(fold, _fold)) return;
    if (attached) _fold.motion.removeListener(_moved);
    _fold = fold;
    if (attached) _fold.motion.addListener(_moved);
    _moved();
  }

  Offset get _shift => Offset(0, back ? -_fold.height : _fold.height);

  void _moved() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _fold.motion.addListener(_moved);
  }

  @override
  void detach() {
    _fold.motion.removeListener(_moved);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset + _shift);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(0, _shift.dy, 0, 1);

  // The child is not where its parent laid it out, so the bounds of this box
  // do not tell what can be hit.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (result, position) =>
            child?.hitTest(result, position: position) ?? false,
      );
}

/// Shows as much of [child] as [fold] is open and reports its full height
/// after each layout that changed it.
class PaletteReveal extends StatelessWidget {
  const PaletteReveal({
    required this.fold,
    required this.onHeight,
    required this.child,
    super.key,
  });

  final PaletteFold fold;
  final ValueChanged<double> onHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: _FoldClipper(fold),
    child: PaletteHeightReport(
      onHeight: onHeight,
      child: RepaintBoundary(child: child),
    ),
  );
}

class _FoldClipper extends CustomClipper<Rect> {
  _FoldClipper(this.fold) : super(reclip: fold.motion);

  final PaletteFold fold;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width, fold.height);

  @override
  bool shouldReclip(_FoldClipper oldClipper) =>
      !identical(fold, oldClipper.fold);
}

/// Tells the height of [child] after each layout that changed it.
class PaletteHeightReport extends SingleChildRenderObjectWidget {
  const PaletteHeightReport({
    required this.onHeight,
    required super.child,
    super.key,
  });

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaletteHeightReport(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderPaletteHeightReport renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderPaletteHeightReport extends RenderProxyBox {
  _RenderPaletteHeightReport(this.onHeight);

  ValueChanged<double> onHeight;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _reported) return;
    final height = _reported = size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && height == _reported) onHeight(height);
    });
  }
}

/// Paints the bar behind its strip and the part of the palette that shows.
class PaletteBackdrop extends CustomPainter {
  PaletteBackdrop({
    required this.fold,
    required this.strip,
    required this.closed,
    required this.open,
    required this.radius,
  }) : super(repaint: fold.motion);

  final PaletteFold fold;

  /// The height of the app bar itself.
  final double strip;
  final Color closed;
  final Color open;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    radius.toRRect(Rect.fromLTWH(0, 0, size.width, strip + fold.height)),
    Paint()..color = Color.lerp(closed, open, fold.opening.value)!,
  );

  @override
  bool shouldRepaint(PaletteBackdrop oldDelegate) =>
      !identical(fold, oldDelegate.fold) ||
      strip != oldDelegate.strip ||
      closed != oldDelegate.closed ||
      open != oldDelegate.open ||
      radius != oldDelegate.radius;
}
