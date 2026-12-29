import "package:typewriter_panel/typewriter_panel.dart";

/// Calls for a look at what it stands on: a white disc with an exclamation mark
/// in the color of what is wrong. White, as nothing else on a colored card is a
/// whole white shape, so it is seen on a red card as well as on any other.
class ProblemSign extends StatelessWidget {
  const ProblemSign({required this.severe, this.size = 24, this.on, super.key});

  final bool severe;
  final double size;

  /// What it stands on, if that is not a card. On something light the disc has
  /// the color and the mark is white, as a white one would be lost there.
  final Color? on;

  /// The colors of a sign, which are the same in light and dark.
  static Color colorOf({required bool severe}) =>
      severe ? AccentGround.danger : AccentGround.warning;

  @override
  Widget build(BuildContext context) {
    final color = colorOf(severe: severe);
    final light = (on?.computeLuminance() ?? 0) > 0.4;
    return CustomPaint(
      size: Size.square(size),
      painter: light
          ? _SignPainter(AccentGround.sign, disc: color)
          : _SignPainter(color, shadow: context.colors.shadow),
    );
  }

  /// Paints a sign with [center], as large as [radius].
  static void paint(
    Canvas canvas,
    Offset center,
    double radius, {
    required Color color,
    Color disc = AccentGround.sign,
    Color? shadow,
    double shows = 1,
  }) {
    if (shadow != null) {
      canvas.drawCircle(
        center + Offset(0, radius * 0.12),
        radius * 1.04,
        Paint()
          ..color = shadow.withValues(alpha: 0.35 * shows)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.22),
      );
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = disc.withValues(alpha: shows),
    );
    final ink = Paint()..color = color.withValues(alpha: shows);
    final wide = radius * 0.34;
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            center.dx - wide / 2,
            center.dy - radius * 0.62,
            center.dx + wide / 2,
            center.dy + radius * 0.16,
          ),
          Radius.circular(wide / 2),
        ),
        ink,
      )
      ..drawCircle(center + Offset(0, radius * 0.46), wide * 0.58, ink);
  }
}

class _SignPainter extends CustomPainter {
  const _SignPainter(this.color, {this.disc = AccentGround.sign, this.shadow});

  final Color color;
  final Color disc;
  final Color? shadow;

  @override
  void paint(Canvas canvas, Size size) => ProblemSign.paint(
    canvas,
    size.center(Offset.zero),
    size.shortestSide / 2,
    color: color,
    disc: disc,
    shadow: shadow,
  );

  @override
  bool shouldRepaint(_SignPainter old) =>
      old.color != color || old.disc != disc || old.shadow != shadow;
}
