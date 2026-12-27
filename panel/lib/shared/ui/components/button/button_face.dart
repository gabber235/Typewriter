import "package:typewriter_panel/typewriter_panel.dart";

/// Everything that decides how a button looks in one frame.
///
/// Flat at rest. The button rises off its base when reached, with a light that
/// follows the pointer. A press strikes it down and floods it with ink from
/// where it landed.
@immutable
final class ButtonPaint {
  const ButtonPaint({
    required this.strength,
    required this.colors,
    required this.radius,
    required this.hover,
    required this.press,
    required this.glow,
    required this.failure,
    required this.pointer,
    required this.pressedAt,
    required this.ink,
    required this.drain,
    required this.focused,
  });

  final ButtonStrength strength;
  final ButtonPalette colors;
  final double radius;

  /// How far a person reached the button and how far it is pressed in. Both are
  /// springs that may pass one.
  final double hover;
  final double press;

  /// How much of the light at the pointer shows, from zero to one.
  final double glow;

  /// How strongly a failure shows, from zero to one.
  final double failure;
  final Offset pointer;
  final Offset pressedAt;
  final double ink;
  final double drain;
  final bool focused;

  /// How far the button is off its base, from zero to a little over one.
  double get lifted => max(0, hover * (1 - press));

  /// How far the button moved down from where it rests.
  double get travel => -4 * lifted;

  double get scale => 1 - 0.03 * press;

  Color get content => Color.lerp(colors.content, colors.onDanger, failure)!;

  Color get fill {
    final reached = clampDouble(max(hover, press), 0, 1);
    final own = strength == ButtonStrength.plain
        ? Color.lerp(colors.fill, colors.reached, reached)!
        : colors.fill;
    return Color.lerp(
      Color.lerp(own, colors.raised, clampDouble(lifted, 0, 1)),
      colors.danger,
      failure,
    )!;
  }

  /// The base below a lifted button.
  Color get below => Color.lerp(colors.below, colors.belowDanger, failure)!;

  /// What stays in place below the button while it lifts.
  CustomPainter get base => _BasePainter(this);

  /// The button itself.
  CustomPainter get face => _FacePainter(this);
}

final class _BasePainter extends CustomPainter {
  const _BasePainter(this.paintOf);

  final ButtonPaint paintOf;

  @override
  void paint(Canvas canvas, Size size) {
    if (paintOf.lifted <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(paintOf.radius),
      ),
      Paint()
        ..color = paintOf.below.withValues(
          // There at once, so the button never seems to float.
          alpha: clampDouble(paintOf.lifted * 5, 0, 1),
        ),
    );
  }

  @override
  bool shouldRepaint(_BasePainter old) => true;
}

final class _FacePainter extends CustomPainter {
  const _FacePainter(this.paintOf);

  final ButtonPaint paintOf;

  @override
  void paint(Canvas canvas, Size size) {
    final it = paintOf;
    final radius = Radius.circular(it.radius);
    final shape = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas
      ..drawRRect(shape, Paint()..color = it.fill)
      ..save()
      ..clipRRect(shape);
    final light = it.colors.light;
    paintShine(
      canvas,
      size,
      pointer: it.pointer,
      color: light.withValues(
        alpha: light.a * clampDouble(it.glow, 0, 1) * (1 - it.failure),
      ),
    );
    _flood(canvas, size);
    canvas.restore();
    if (it.focused) {
      canvas.drawRRect(
        shape.inflate(3),
        Paint()
          ..color = it.colors.focusRing
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  void _flood(Canvas canvas, Size size) {
    final strength = 0.26 * (1 - paintOf.drain);
    if (paintOf.ink <= 0 || strength <= 0) return;
    final reach = Offset(size.width, size.height).distance;
    canvas.drawCircle(
      paintOf.pressedAt,
      reach * Curves.easeOutCubic.transform(paintOf.ink),
      Paint()..color = paintOf.colors.content.withValues(alpha: strength),
    );
  }

  @override
  bool shouldRepaint(_FacePainter old) => true;
}
