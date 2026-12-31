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
    this.weight = HoldWeight.light,
    this.held = 0,
    this.gripped = false,
    this.spent = 0,
    this.surface,
    this.still = false,
    this.rise = 4,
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

  /// How heavy the button is to hold, and how much of that time has passed.
  final HoldWeight weight;
  final double held;

  /// Whether a person holds it now, and not lets it run back.
  final bool gripped;

  /// How much of a hold that was long enough still shows, from one to zero.
  final double spent;

  /// What the button lies on, for the part of a hold it has filled.
  final Color? surface;

  /// Whether nothing may move, so the held ink fades in where it is.
  final bool still;
  final TextDirection direction;

  /// How far it comes off its base when reached.
  final double rise;

  /// How much of the button a hold has filled.
  double get swept => spent > 0 ? 1 : weight.filled(held);

  /// How far the button is off to the side.
  double get tremble => still || !gripped ? 0 : weight.shake(held);

  /// How far the button is off its base, from zero to a little over one.
  double get lifted => max(0, hover * (1 - press));

  /// How far the button moved down from where it rests.
  double get travel =>
      -rise * lifted + (spent > 0 ? spent : swept) * weight.sink;

  double get scale =>
      1 - 0.03 * press - weight.squeeze * (spent > 0 ? spent : swept);

  Color get content => Color.lerp(
    Color.lerp(colors.content, colors.onDanger, failure),
    inkedContent,
    // Without motion everything turns together.
    still && spent == 0 ? swept : 0,
  )!;

  /// The color of what stands on the part a hold has filled. The button turns
  /// inside out: its content becomes its fill, and the other way around.
  Color get inkedContent => switch (surface) {
    final surface? => Color.alphaBlend(fill, surface),
    null => fill,
  };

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

  /// The part of a button of [size] that a hold has filled.
  Path sweep(Size size) {
    if (still) return Path()..addRect(Offset.zero & size);
    if (spent > 0) {
      // It runs out at the far side, so the label can always be read.
      final left = size.width * spent;
      return Path()..addRect(
        Rect.fromLTWH(
          direction == TextDirection.ltr ? size.width - left : 0,
          0,
          left,
          size.height,
        ),
      );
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
    if (direction == TextDirection.ltr) return shape;
    return shape.transform(
      (Matrix4.diagonal3Values(-1, 1, 1)..setEntry(0, 3, size.width)).storage,
    );
  }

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
    final it = paintOf;
    if (it.swept <= 0) return;
    final faded = it.still ? it.swept : 1.0;
    canvas.drawPath(
      it.sweep(size),
      Paint()..color = it.colors.content.withValues(alpha: faded),
    );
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

/// Shows its child in another color where a hold has filled the button.
class InkedContent extends SingleChildRenderObjectWidget {
  const InkedContent({required this.paint, super.child, super.key});

  final ButtonPaint paint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderInkedContent(paint);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderInkedContent).follow(paint);
}

final class _RenderInkedContent extends RenderProxyBox {
  _RenderInkedContent(this._paintOf);

  ButtonPaint _paintOf;

  void follow(ButtonPaint next) {
    final layered = alwaysNeedsCompositing;
    _paintOf = next;
    if (alwaysNeedsCompositing != layered) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _paintOf.spent > 0 && !_paintOf.still;

  @override
  void paint(PaintingContext context, Offset offset) {
    final it = _paintOf;
    if (alwaysNeedsCompositing) return _runOut(context, offset);
    super.paint(context, offset);
    // A child with layers of its own cannot be painted twice. It has them only
    // while its action runs, when no one holds it.
    if (it.still || it.swept <= 0 || needsCompositing) return;
    context.canvas
      ..save()
      ..clipPath(it.sweep(size).shift(offset))
      ..saveLayer(
        offset & size,
        Paint()
          ..colorFilter = ColorFilter.mode(it.inkedContent, BlendMode.srcIn),
      );
    super.paint(context, offset);
    context.canvas
      ..restore()
      ..restore();
  }

  void _runOut(PaintingContext context, Offset offset) {
    final it = _paintOf;
    final left = it.sweep(size).getBounds().left / size.width;
    final ltr = it.direction == TextDirection.ltr;
    final edge = ltr ? left : it.spent;
    context.pushLayer(
      ShaderMaskLayer(
        shader: LinearGradient(
          colors: [
            for (final inked in [!ltr, !ltr, ltr, ltr])
              if (inked) it.inkedContent else it.content,
          ],
          stops: [0, edge, edge, 1],
        ).createShader(Offset.zero & size),
        maskRect: offset & size,
        blendMode: BlendMode.srcIn,
      ),
      super.paint,
      offset,
    );
  }
}
