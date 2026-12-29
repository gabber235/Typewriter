import "package:typewriter_panel/typewriter_panel.dart";

/// A sheet of paper whose lower right corner is folded over.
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
      Path()..addRRect(RRect.fromRectAndRadius(rect, corner)),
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
    return CustomPaint(
      painter: _SheetShadow(shape, shadows),
      foregroundPainter: _SheetFold(
        shape,
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12),
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: child,
      ),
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

class _SheetFold extends CustomPainter {
  const _SheetFold(this.shape, this.color);

  final PaperSheetShape shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    shape.getFoldPath(Offset.zero & size),
    Paint()..color = color,
  );

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_SheetFold old) =>
      old.shape != shape || old.color != color;
}
