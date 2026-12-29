import "package:typewriter_panel/typewriter_panel.dart";

/// A sheet of paper, cut by hand, whose lower right corner is folded over.
class PaperSheetShape extends OutlinedBorder {
  const PaperSheetShape({required this.corner});

  /// How the other corners are rounded.
  final Radius corner;

  /// How far the corner is folded over on a sheet of [size].
  static double foldOf(Size size) => min(20, size.shortestSide / 2);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final fold = foldOf(rect.size);
    return Path.combine(
      PathOperation.difference,
      drawnOutline(rect, corner: corner.x, sway: 1.6),
      Path()..addPolygon([
        rect.bottomRight + Offset(0, -fold),
        rect.bottomRight + Offset(1, -fold),
        rect.bottomRight + const Offset(1, 1),
        rect.bottomRight + Offset(-fold, 1),
        rect.bottomRight + Offset(-fold, 0),
      ], true),
    );
  }

  /// The part that is folded over and shows the back of the sheet.
  Path getFoldPath(Rect rect) {
    final fold = foldOf(rect.size);
    final Rect(:right, :bottom) = rect;
    return Path()
      ..moveTo(right, bottom - fold)
      ..lineTo(right - fold + 4, bottom - fold)
      ..quadraticBezierTo(
        right - fold,
        bottom - fold,
        right - fold,
        bottom - fold + 4,
      )
      ..lineTo(right - fold, bottom)
      ..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  PaperSheetShape copyWith({BorderSide? side}) => this;

  @override
  ShapeBorder scale(double t) => PaperSheetShape(corner: corner * t);

  @override
  bool operator ==(Object other) =>
      other is PaperSheetShape && other.corner == corner;

  @override
  int get hashCode => corner.hashCode;
}

/// Lays [child] on a [PaperSheetShape]. [child] brings its own color.
class PaperSheet extends StatelessWidget {
  const PaperSheet({required this.child, this.shadows = const [], super.key});

  final List<BoxShadow> shadows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = PaperSheetShape(corner: context.shapes.smallRadius);
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    final colors = context.colors;
    return CustomPaint(
      painter: _SheetShadow(shape, shadows),
      foregroundPainter: _SheetFold(
        shape,
        back: (dark ? colors.contentPrimary : colors.canvas).withValues(
          alpha: dark ? 0.16 : 0.45,
        ),
        shade: colors.shadow.withValues(alpha: dark ? 0.4 : 0.16),
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: child,
      ),
    );
  }
}

/// The light on a [PaperSheet], which falls from its upper left. [child] lies on
/// the sheet, and keeps its own color.
class SheetLight extends StatelessWidget {
  const SheetLight({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    final colors = context.colors;
    final light = dark ? colors.contentPrimary : colors.canvas;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            light.withValues(alpha: dark ? 0.07 : 0.28),
            light.withValues(alpha: 0),
            colors.shadow.withValues(alpha: 0),
            colors.shadow.withValues(alpha: dark ? 0.14 : 0.05),
          ],
          stops: const [0, 0.5, 0.5, 1],
        ),
      ),
      child: child,
    );
  }
}

/// The words on a [PaperSheet]. More than fit on it fade out at its edge, and
/// scroll along with who writes there.
class SheetWords extends StatelessWidget {
  const SheetWords({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => FadingEdges(
    child: SingleChildScrollView(
      primary: false,
      // A wheel over a sheet that nobody writes on moves the canvas.
      physics: PresentationInteractionScope.of(context).writing
          ? null
          : const NeverScrollableScrollPhysics(),
      child: child,
    ),
  );
}

class _SheetShadow extends CustomPainter {
  const _SheetShadow(this.shape, this.shadows);

  final PaperSheetShape shape;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    for (final shadow in shadows) {
      canvas.drawPath(
        shape.getOuterPath((shadow.offset & size).inflate(shadow.spreadRadius)),
        shadow.toPaint(),
      );
    }
  }

  @override
  bool shouldRepaint(_SheetShadow old) =>
      old.shape != shape || !listEquals(old.shadows, shadows);
}

/// The corner of a sheet that is folded over, and its shadow.
class _SheetFold extends CustomPainter {
  const _SheetFold(this.shape, {required this.back, required this.shade});

  final PaperSheetShape shape;
  final Color back;
  final Color shade;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = Offset.zero & size;
    final fold = shape.getFoldPath(sheet);
    canvas
      ..save()
      ..clipPath(shape.getOuterPath(sheet))
      ..drawPath(
        fold.shift(const Offset(-1.5, -1.5)),
        Paint()
          ..color = shade
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      )
      ..restore()
      ..drawPath(fold, Paint()..color = back);
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_SheetFold old) =>
      old.shape != shape || old.back != back || old.shade != shade;
}
