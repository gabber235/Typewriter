import "package:typewriter_panel/typewriter_panel.dart";

/// The colors of a surface that a person puts something into.
///
/// Buttons rise off the panel. A well is the opposite: a dark hollow that sinks
/// further in while a person is at it.
@immutable
final class WellColors {
  const WellColors({
    required this.fill,
    required this.shade,
    required this.light,
  });

  factory WellColors.of(BuildContext context, {Color? fill}) {
    final dark = context.isDarkMode;
    final own = fill ?? fillOn(Surface.colorOf(context), dark: dark);
    return WellColors(
      fill: own,
      shade: Color.lerp(own, Colors.black, dark ? 0.9 : 0.16)!,
      light: Colors.white.withValues(alpha: dark ? 0.05 : 0.7),
    );
  }

  /// What a well looks like at rest on [surface].
  static Color fillOn(Color surface, {required bool dark}) => Color.alphaBlend(
    Colors.black.withValues(alpha: dark ? 0.46 : 0.055),
    surface,
  );

  /// The same well with a hint of [tint] on its floor.
  WellColors tinted(Color tint) => WellColors(
    fill: Color.alphaBlend(tint, fill),
    shade: shade,
    light: light,
  );

  final Color fill;

  /// The shadow its upper edge throws into it once it sinks.
  final Color shade;

  /// The light its lower edge catches.
  final Color light;
}

/// Paints a well that is [sunk] this far, from zero to a little over one.
void paintWell(
  Canvas canvas,
  RRect shape, {
  required WellColors colors,
  required double sunk,
  double depth = 3,
}) {
  if (sunk <= 0) {
    canvas.drawRRect(shape, Paint()..color = colors.fill);
    return;
  }
  canvas
    ..drawRRect(shape, Paint()..color = colors.shade)
    ..save()
    ..clipRRect(shape)
    ..drawRRect(
      shape.shift(Offset(0, depth * sunk)),
      Paint()..color = colors.fill,
    )
    ..drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRRect(shape),
        Path()..addRRect(shape.shift(const Offset(0, -1))),
      ),
      Paint()
        ..color = colors.light.withValues(
          alpha: colors.light.a * clampDouble(sunk, 0, 1),
        ),
    )
    ..restore();
}

/// Paints the piece of a control that a person moves, and returns how far it
/// stands above where it rests.
///
/// It lies flat until it is reached. Then it pops up a little and shows its own
/// side, which says "take me". Holding it [pressed] pushes it below its rest.
double paintPiece(
  Canvas canvas,
  RRect shape, {
  required Color color,
  required double popped,
  double pressed = 0,
}) {
  final lift = -1.5 * popped + pressed;
  if (popped > 0) {
    canvas.drawRRect(
      shape.shift(Offset(0, 0.75 * popped)),
      Paint()..color = Color.lerp(color, Colors.black, 0.42)!,
    );
  }
  canvas.drawRRect(shape.shift(Offset(0, lift)), Paint()..color = color);
  return lift;
}

/// Draws the ring that shows where the keyboard is, or that a value is wrong.
void paintRing(Canvas canvas, RRect shape, Color color, {double gap = 0}) {
  if (color.a <= 0) return;
  canvas.drawRRect(
    shape.inflate(gap == 0 ? -1 : gap),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
}

/// A well around [child] that sinks while a pointer is over it or it is [open].
class Well extends HookWidget {
  const Well({
    required this.child,
    this.open = false,
    this.enabled = true,
    this.reacts = true,
    this.ring,
    this.mark,
    this.fill,
    this.side,
    this.borderRadius = const BorderRadius.all(Radius.circular(radius)),
    this.cursor = MouseCursor.defer,
    super.key,
  });

  static const radius = 10.0;

  final Widget child;

  /// Whether a person is working in it.
  final bool open;
  final bool enabled;

  /// Whether it sinks under the pointer. A field that only shows its value does
  /// not.
  final bool reacts;

  /// The color of the ring that shows the keyboard is here, or null while it
  /// is not.
  final Color? ring;

  /// The color of the line that says something about the value, such as that it
  /// is wrong. The [ring] then stands around it, so both show.
  final Color? mark;

  /// Replaces the color the well has on the surface below it.
  final Color? fill;

  /// A line a creator asked for.
  final BorderSide? side;
  final BorderRadius borderRadius;
  final MouseCursor cursor;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final hovered = useState(false);
    final sink = useSpringTo(
      enabled && (open || reacts && hovered.value) ? 1 : 0,
      still: still,
      // Sinking settles without a bounce, which would read as rising.
      stiffness: 600,
      damping: 49,
    );
    final ringShown = useSpringTo(
      ring == null ? 0 : 1,
      still: still,
      stiffness: 1600,
      damping: 80,
    );
    final markShown = useSpringTo(
      mark == null ? 0 : 1,
      still: still,
      stiffness: 1600,
      damping: 80,
    );
    final working = useSpringTo(
      open ? 1 : 0,
      still: still,
      stiffness: 1600,
      damping: 80,
    );
    final lastRing = useRef(ring);
    if (ring != null) lastRing.value = ring;
    final lastMark = useRef(mark);
    if (mark != null) lastMark.value = mark;
    final colors = WellColors.of(context, fill: fill);

    return MouseRegion(
      cursor: cursor,
      onEnter: (_) => hovered.value = true,
      onExit: (_) => hovered.value = false,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          sink.controller,
          ringShown.controller,
          markShown.controller,
          working.controller,
        ]),
        child: Surface(
          color: colors.fill,
          child: Opacity(opacity: enabled ? 1 : 0.38, child: child),
        ),
        builder: (context, child) => CustomPaint(
          painter: _WellPainter(
            colors: (mark ?? ring) == null
                ? colors
                : colors.tinted(
                    (mark ?? ring)!.withValues(
                      alpha: 0.09 * clampDouble(working.value, 0, 1),
                    ),
                  ),
            sunk: sink.value,
            borderRadius: borderRadius,
            side: side,
            faded: !enabled,
          ),
          foregroundPainter: RingPainter(
            color: (lastRing.value ?? Colors.transparent).withValues(
              alpha: clampDouble(ringShown.value, 0, 1),
            ),
            borderRadius:
                borderRadius +
                BorderRadius.circular(3 * clampDouble(markShown.value, 0, 1)),
            working: clampDouble(working.value, 0, 1),
            gap: 3 * clampDouble(markShown.value, 0, 1),
            mark: (lastMark.value ?? Colors.transparent).withValues(
              alpha: clampDouble(markShown.value, 0, 1),
            ),
          ),
          // What stands in it keeps still. Text that moves less than a pixel
          // jitters.
          child: Bone.ground(radius: borderRadius.topLeft.x, child: child),
        ),
      ),
    );
  }
}

final class _WellPainter extends CustomPainter {
  const _WellPainter({
    required this.colors,
    required this.sunk,
    required this.borderRadius,
    required this.side,
    required this.faded,
  });

  final WellColors colors;
  final double sunk;
  final BorderRadius borderRadius;
  final BorderSide? side;
  final bool faded;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = borderRadius.toRRect(Offset.zero & size);
    if (faded) {
      canvas.drawRRect(
        shape,
        Paint()..color = colors.fill.withValues(alpha: colors.fill.a * 0.5),
      );
    } else {
      paintWell(canvas, shape, colors: colors, sunk: sunk);
    }
    if (side case final side? when side.style != BorderStyle.none) {
      canvas.drawRRect(shape.deflate(side.width / 2), side.toPaint());
    }
  }

  @override
  bool shouldRepaint(_WellPainter old) =>
      old.colors != colors ||
      old.sunk != sunk ||
      old.borderRadius != borderRadius ||
      old.side != side ||
      old.faded != faded;
}

/// Draws the ring around a place the keyboard can stand on or work in.
final class RingPainter extends CustomPainter {
  const RingPainter({
    required this.color,
    required this.borderRadius,
    required this.working,
    this.gap = 0,
    this.mark = Colors.transparent,
  });

  /// The line at the edge itself, which the ring leaves room for.
  final Color mark;

  final Color color;
  final BorderRadius borderRadius;

  /// How far a person is inside it, from zero to one.
  final double working;

  /// How far it stays away from what it goes around.
  final double gap;

  /// A thin line says that the keyboard stands on it. A thick one that glows
  /// says that what a person types goes into it.
  @override
  void paint(Canvas canvas, Size size) {
    final shape = borderRadius.toRRect((Offset.zero & size).inflate(gap));
    final width = 1 + working;
    if (mark.a > 0) {
      canvas.drawRRect(
        shape.deflate(gap + 0.75),
        Paint()
          ..color = mark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    if (color.a <= 0) return;
    if (working > 0) {
      canvas.drawRRect(
        shape.inflate(1.5),
        Paint()
          ..color = color.withValues(alpha: color.a * 0.28 * working)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
    canvas.drawRRect(
      shape.deflate(width / 2),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(RingPainter old) =>
      old.color != color ||
      old.borderRadius != borderRadius ||
      old.working != working ||
      old.gap != gap ||
      old.mark != mark;
}
