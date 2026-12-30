import "package:typewriter_panel/typewriter_panel.dart";

/// Places a child over a checkerboard that makes transparency visible.
///
/// The child remains responsible for its color and shape. The board is clipped
/// to [borderRadius] so previews and controls share the same boundary.
class Checkerboard extends StatelessWidget {
  const Checkerboard({
    required this.child,
    this.borderRadius = BorderRadius.zero,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: borderRadius,
    child: CustomPaint(painter: const _CheckerboardPainter(), child: child),
  );
}

/// Shows one color, over a checkerboard only when it is see through.
class ColorPreview extends StatelessWidget {
  const ColorPreview({
    required this.color,
    required this.size,
    required this.borderRadius,
    super.key,
  });

  final Color color;
  final double size;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final filled = SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: borderRadius),
      ),
    );
    return color.a == 1
        ? filled
        : Checkerboard(borderRadius: borderRadius, child: filled);
  }
}

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter();

  @override
  void paint(Canvas canvas, Size size) =>
      paintCheckers(canvas, Offset.zero & size);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
