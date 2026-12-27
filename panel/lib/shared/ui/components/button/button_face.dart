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
    required this.focused,
    this.glow = 0,
    this.failure = 0,
    this.pointer = Offset.zero,
    this.pressedAt = Offset.zero,
    this.ink = 0,
    this.drain = 0,
    this.held = 0,
    this.still = false,
    this.direction = TextDirection.ltr,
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

  /// How much of the time a person held the button has passed.
  final double held;

  /// Whether nothing may move, so the held ink fades in where it is.
  final bool still;
  final TextDirection direction;

  /// How much of the button the held ink covers. Fast at first, so that holding
  /// shows at once that something happens.
  double get swept =>
      lerpDouble(held, Curves.easeOutCubic.transform(held), 0.35)!;

  /// The button shivers once, just before it lets go.
  double get tremble {
    final along = (held - 0.84) / 0.12;
    if (along <= 0 || along >= 1) return 0;
    return sin(along * pi * 6) * sin(along * pi) * 2;
  }

  /// How far the button is off its base, from zero to a little over one.
  double get lifted => max(0, hover * (1 - press));

  /// How far the button moved down from where it rests.
  double get travel => -4 * lifted;

  double get scale => 1 - 0.03 * press - 0.02 * swept;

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

/// How strongly the ink of a press covers the button.
const _inkStrength = 0.26;

final class _BasePainter extends CustomPainter {
  const _BasePainter(this.paintOf);

  final ButtonPaint paintOf;

  @override
  void paint(Canvas canvas, Size size) {
    final it = paintOf;
    if (it.lifted <= 0) return;
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(it.radius),
    );
    // There at once, so the button never seems to float.
    final shown = clampDouble(it.lifted * 5, 0, 1);
    if (it.strength != ButtonStrength.plain) {
      canvas.drawRRect(
        shape,
        Paint()..color = it.below.withValues(alpha: shown),
      );
      return;
    }
    // The face of a plain button fades away while it sinks. A whole base would
    // shine through it, so only the edge below the face is there.
    final face = shape.shift(Offset(0, it.travel)).deflate(0.5);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRRect(shape),
        Path()..addRRect(face),
      ),
      Paint()
        ..color = it.below.withValues(
          alpha: shown * clampDouble(max(it.hover, it.press), 0, 1),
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
    _sweep(canvas, size);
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

  /// Ink that runs through the button from its start while a person holds it.
  void _sweep(Canvas canvas, Size size) {
    final swept = paintOf.swept;
    if (swept <= 0) return;
    final ink = paintOf.colors.content;
    if (paintOf.still) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = ink.withValues(alpha: _inkStrength * swept),
      );
      return;
    }
    // The front bulges like liquid and is flat again when it arrives.
    final bulge = min(14, size.width / 4) * sin(pi * swept);
    final front = size.width * swept;
    final shape = Path()
      ..lineTo(front - bulge / 2, 0)
      ..quadraticBezierTo(
        front + bulge * 1.5,
        size.height / 2,
        front - bulge / 2,
        size.height,
      )
      ..lineTo(0, size.height)
      ..close();
    canvas.save();
    if (paintOf.direction == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    canvas
      ..drawPath(shape, Paint()..color = ink.withValues(alpha: _inkStrength))
      ..restore();
  }

  void _flood(Canvas canvas, Size size) {
    final strength = _inkStrength * (1 - paintOf.drain);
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
