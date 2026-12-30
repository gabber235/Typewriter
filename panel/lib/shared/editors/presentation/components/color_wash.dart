import "package:typewriter_panel/typewriter_panel.dart";

/// The uneven outline of a [ColorWash]. It keeps off the edge of its place, so
/// a wash never touches what stands beside it.
class ColorWashShape extends OutlinedBorder {
  const ColorWashShape();

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => drawnOutline(
    rect.deflate(min(6, rect.shortestSide / 8)),
    corner: 20,
    sway: 5,
  );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ColorWashShape copyWith({BorderSide? side}) => this;

  @override
  ShapeBorder scale(double t) => this;
}

/// Lays [child] on a wash of its own color, which gathers in [color] at the
/// edge as watercolor does while it dries.
class ColorWash extends StatelessWidget {
  const ColorWash({
    required this.color,
    required this.duration,
    required this.child,
    super.key,
  });

  final Color color;

  /// How long another [color] takes to come up.
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipPath(
    clipper: const ShapeBorderClipper(shape: ColorWashShape()),
    child: TweenAnimationBuilder(
      tween: ColorTween(end: color),
      duration: duration,
      builder: (context, color, child) =>
          CustomPaint(painter: _WashEdge(color!), child: child),
      child: child,
    ),
  );
}

class _WashEdge extends CustomPainter {
  const _WashEdge(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = const ColorWashShape().getOuterPath(Offset.zero & size);
    for (final (width, blur, strength) in const [
      (36.0, 14.0, 0.45),
      (5.0, 2.0, 0.5),
    ]) {
      canvas.drawPath(
        edge,
        Paint()
          ..color = color.withValues(alpha: color.a * strength)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
      );
    }
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_WashEdge old) => old.color != color;
}
