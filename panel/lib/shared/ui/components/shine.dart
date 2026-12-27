import "package:typewriter_panel/typewriter_panel.dart";

/// Marks what a person can click: light falls on it where the pointer is.
///
/// Goes between the background of a surface and [child], its content. Anything
/// that cannot be clicked right now is not [active] and stays dark.
class Shine extends HookWidget {
  const Shine({
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.active = true,
    this.color,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool active;

  /// The light at its strongest, or null for light in the color of text.
  final Color? color;

  /// Light in the color of text, for a surface without a color of its own.
  static Color neutral(BuildContext context) => context.colors.contentPrimary
      .withValues(alpha: context.isDarkMode ? 0.22 : 0.12);

  @override
  Widget build(BuildContext context) {
    final light = usePointerLight(active: active);
    final color = this.color ?? neutral(context);
    return light.follow(
      ListenableBuilder(
        listenable: light,
        child: child,
        builder: (context, child) => CustomPaint(
          painter: _ShinePainter(
            pointer: light.at,
            color: color.withValues(alpha: color.a * light.strength),
            borderRadius: borderRadius,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A light that stays with the pointer over a widget, and is out while the
/// pointer is elsewhere.
PointerLight usePointerLight({bool active = true}) {
  final light = PointerLight._(
    useValueNotifier(Offset.zero),
    useState(false),
    useAnimationController(duration: const Duration(milliseconds: 140)),
  );
  final lit = active && light._over.value;
  useEffect(() {
    lit ? light._strength.forward() : light._strength.reverse();
    return null;
  }, [lit]);
  return light;
}

@immutable
final class PointerLight implements Listenable {
  const PointerLight._(this._at, this._over, this._strength);

  final ValueNotifier<Offset> _at;
  final ValueNotifier<bool> _over;
  final AnimationController _strength;

  /// Where the pointer is, or was last.
  Offset get at => _at.value;

  /// From 0, out, to 1.
  double get strength => _strength.value;

  /// Follows the pointer over [child].
  Widget follow(Widget child) => MouseRegion(
    opaque: false,
    onEnter: (event) {
      _at.value = event.localPosition;
      _over.value = true;
    },
    onHover: (event) => _at.value = event.localPosition,
    onExit: (_) => _over.value = false,
    child: child,
  );

  @override
  void addListener(VoidCallback listener) {
    _at.addListener(listener);
    _strength.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _at.removeListener(listener);
    _strength.removeListener(listener);
  }

  @override
  bool operator ==(Object other) =>
      other is PointerLight && other._strength == _strength;

  @override
  int get hashCode => _strength.hashCode;
}

/// Lets light of [color] fall on a surface of [size] at [pointer].
///
/// The light is wider than it is high and reaches past the top and bottom of a
/// row or button, so it reads as a lit surface and not as a spot.
void paintShine(
  Canvas canvas,
  Size size, {
  required Offset pointer,
  required Color color,
}) {
  if (color.a <= 0) return;
  const wide = 2.2;
  final reach = clampDouble(size.height * 1.15, 32, 140);
  canvas
    ..save()
    ..clipRect(Offset.zero & size)
    ..translate(pointer.dx, pointer.dy)
    ..scale(wide, 1);
  final area = Rect.fromCircle(center: Offset.zero, radius: reach);
  canvas
    ..drawRect(
      area,
      Paint()
        ..shader = RadialGradient(
          colors: [
            for (final share in const [1.0, 0.68, 0.26, 0.0])
              color.withValues(alpha: color.a * share),
          ],
          stops: const [0, 0.3, 0.68, 1],
        ).createShader(area),
    )
    ..restore();
}

final class _ShinePainter extends CustomPainter {
  const _ShinePainter({
    required this.pointer,
    required this.color,
    required this.borderRadius,
  });

  final Offset pointer;
  final Color color;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a <= 0) return;
    canvas
      ..save()
      ..clipRRect(borderRadius.toRRect(Offset.zero & size));
    paintShine(canvas, size, pointer: pointer, color: color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShinePainter old) =>
      old.pointer != pointer ||
      old.color != color ||
      old.borderRadius != borderRadius;
}
