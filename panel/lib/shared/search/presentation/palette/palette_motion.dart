import "package:typewriter_panel/typewriter_panel.dart";

/// How far the palette is unfolded below the app bar.
///
/// Everything that moves with the palette reads [height] while it paints, so a
/// frame of the motion neither builds nor lays out the results or the
/// workspace.
final class PaletteFold {
  PaletteFold(TickerProvider vsync)
    : opening = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 220),
      ),
      _resizing = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 165),
        value: 1,
      );

  static const curve = Cubic(0.27, 0.12, 0.27, 1);

  /// From 0, folded into the app bar, to 1, fully open.
  final AnimationController opening;
  final AnimationController _resizing;

  var _from = 0.0;
  var _to = 0.0;

  late final Listenable motion = Listenable.merge([opening, _resizing]);

  double get height => opening.value * _extent;

  double get _extent =>
      _from + (_to - _from) * Curves.easeOut.transform(_resizing.value);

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
  void fit(double height, {required bool animate}) {
    if (height == _to) return;
    _from = _extent;
    _to = height;
    if (animate && opening.value > 0) {
      _resizing.forward(from: 0);
    } else {
      _resizing.value = 1;
    }
  }

  void dispose() {
    opening.dispose();
    _resizing.dispose();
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
