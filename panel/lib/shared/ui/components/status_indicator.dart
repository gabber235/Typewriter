import "package:typewriter_panel/typewriter_panel.dart";

/// How something that runs by itself is doing.
enum StatusTone {
  active,

  /// On its way to another state, such as starting or catching up.
  working,

  /// It runs, but not as it should.
  warning,
  error,
  offline,

  /// Was there a moment ago, so it may well come back.
  justLeft,

  /// Has not been there for days.
  longGone,

  /// Was never there.
  neverSeen;

  Color color(BuildContext context) => switch (this) {
    active => context.colors.online,
    working => context.colors.info,
    warning => context.colors.warning,
    error => context.colors.danger,
    offline || longGone || neverSeen => context.colors.offline,
    justLeft => context.colors.online,
  };

  /// Whether it says that nothing runs, which asks for less attention.
  bool get quiet => switch (this) {
    offline || longGone || neverSeen => true,
    _ => false,
  };

  _MarkShape get _shape => switch (this) {
    active => const _MarkShape(dot: 3.5, halo: 1),
    working => const _MarkShape(arc: 0.3, track: 0.28, radius: 4.5),
    warning => const _MarkShape(triangle: 1),
    error => const _MarkShape(cross: 1),
    offline => const _MarkShape(arc: 1),
    justLeft => const _MarkShape(arc: 1, radius: 4.75, dot: 2),
    longGone => const _MarkShape(track: 0.6, bar: 1),
    neverSeen => const _MarkShape(dashes: 1),
  };
}

/// Tells how something is doing: a mark, and what that means in words.
///
/// Every tone has a shape of its own, so nobody has to tell the colors apart.
class StatusIndicator extends StatelessWidget {
  const StatusIndicator({
    required this.tone,
    required this.label,
    this.ink,
    super.key,
  });

  final StatusTone tone;
  final String label;

  /// Colors everything alike, for a surface that has a color of its own.
  final Color? ink;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(
        child: StatusMark(tone: tone, color: ink),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color:
                ink ??
                (tone.quiet
                    ? Surface.secondaryForegroundOf(context)
                    : Surface.foregroundOf(context)),
          ),
        ),
      ),
    ],
  );
}

/// Tells whether something is connected, and since when it is not.
class ConnectionIndicator extends HookWidget {
  const ConnectionIndicator({required this.isOnline, this.lastSeen, super.key});

  final bool isOnline;

  /// When it was last connected, or null when it never was.
  final DateTime? lastSeen;

  /// A restart takes less than this.
  static const _justLeft = Duration(minutes: 5);

  @override
  Widget build(BuildContext context) {
    final now = clock.now();
    final seen = lastSeen?.describeRelativeTo(now: now);
    useRefreshAt(
      isOnline || seen == null
          ? now.add(const Duration(minutes: 1))
          : seen.nextRefreshAt,
    );
    if (isOnline) {
      return const StatusIndicator(tone: StatusTone.active, label: "Online");
    }
    return StatusIndicator(
      tone: switch (lastSeen) {
        null => StatusTone.neverSeen,
        final seen => switch (now.difference(seen)) {
          < _justLeft => StatusTone.justLeft,
          < const Duration(days: 1) => StatusTone.offline,
          _ => StatusTone.longGone,
        },
      },
      label: switch (seen?.compact) {
        null => "Never connected",
        final ago => "Last seen ${ago.toLowerCase()}",
      },
    );
  }
}

/// The mark of a [StatusTone]. A new tone grows out of the one before, and
/// becoming active sends out one ripple.
class StatusMark extends HookWidget {
  const StatusMark({required this.tone, this.color, super.key});

  final StatusTone tone;
  final Color? color;

  static const size = 12.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final arrives = useAnimationController(
      duration: const Duration(milliseconds: 600),
      initialValue: 1,
    );
    final look = _Mark(tone._shape, color ?? tone.color(context));
    final from = useRef(look);
    final to = useRef(look);
    final toneBefore = useRef(tone);
    if (toneBefore.value != tone || to.value.color != look.color) {
      final along = _StatusPainter.along(arrives.value);
      // Leaves from what is on screen, also when that was still changing.
      from.value = _Mark.lerp(from.value, to.value, along);
      to.value = look;
      if (toneBefore.value == tone || still) {
        arrives.value = 1;
      } else {
        unawaited(arrives.forward(from: 0));
      }
      toneBefore.value = tone;
    }
    final turns = useAnimationController(duration: const Duration(seconds: 1));
    useEffect(() {
      final turning = tone == StatusTone.working && !still;
      // Something may stay busy for long, and a page full of it would never
      // come to rest.
      turning ? unawaited(turns.repeat(count: 3)) : turns.stop();
      return null;
    }, [tone, still]);
    return CustomPaint(
      size: const Size.square(size),
      painter: _StatusPainter(
        from: from.value,
        to: to.value,
        arrives: arrives,
        turns: turns,
      ),
    );
  }
}

/// How much of each part a mark has. Between two marks every part grows or
/// shrinks, so any tone can become any other.
@immutable
final class _MarkShape {
  const _MarkShape({
    this.arc = 0,
    this.track = 0,
    this.radius = 4,
    this.dashes = 0,
    this.dot = 0,
    this.halo = 0,
    this.bar = 0,
    this.triangle = 0,
    this.cross = 0,
  });

  /// The share of the ring that is drawn, on a [track] this strong.
  final double arc;
  final double track;
  final double radius;
  final double dashes;

  /// The radius of the dot in the middle.
  final double dot;
  final double halo;
  final double bar;
  final double triangle;
  final double cross;

  static _MarkShape lerp(_MarkShape a, _MarkShape b, double t) {
    double between(double Function(_MarkShape shape) part) =>
        max(0, part(a) + (part(b) - part(a)) * t);
    return _MarkShape(
      arc: between((shape) => shape.arc),
      track: between((shape) => shape.track),
      radius: between((shape) => shape.radius),
      dashes: between((shape) => shape.dashes),
      dot: between((shape) => shape.dot),
      halo: between((shape) => shape.halo),
      bar: between((shape) => shape.bar),
      triangle: between((shape) => shape.triangle),
      cross: between((shape) => shape.cross),
    );
  }
}

@immutable
final class _Mark {
  const _Mark(this.shape, this.color);

  final _MarkShape shape;
  final Color color;

  static _Mark lerp(_Mark a, _Mark b, double t) => _Mark(
    _MarkShape.lerp(a.shape, b.shape, t),
    Color.lerp(a.color, b.color, clampDouble(t, 0, 1))!,
  );
}

final class _StatusPainter extends CustomPainter {
  _StatusPainter({
    required this.from,
    required this.to,
    required this.arrives,
    required this.turns,
  }) : super(repaint: Listenable.merge([arrives, turns]));

  final _Mark from;
  final _Mark to;
  final Animation<double> arrives;
  final Animation<double> turns;

  static double along(double time) => Curves.easeOutBack.transform(time);

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final t = along(arrives.value);
    final _Mark(:shape, :color) = _Mark.lerp(from, to, t);
    Paint line(double strength, [double width = 2]) => Paint()
      ..color = color.withValues(alpha: color.a * clampDouble(strength, 0, 1))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    final ring = Rect.fromCircle(center: middle, radius: shape.radius);

    if (shape.halo > 0) {
      final out = arrives.value;
      final arriving = out < 1 && to.shape.halo > from.shape.halo;
      canvas.drawCircle(
        middle,
        arriving ? 6 + 6 * out : 6,
        Paint()
          ..color = color.withValues(
            alpha: arriving ? 0.5 * (1 - out) : 0.22 * min(1, shape.halo),
          ),
      );
    }
    if (shape.track > 0) canvas.drawOval(ring, line(shape.track));
    if (shape.arc > 0) {
      canvas.drawArc(
        ring,
        turns.value * 2 * pi - pi / 2,
        min(1, shape.arc) * 2 * pi,
        false,
        line(shape.arc * 8),
      );
    }
    if (shape.dashes > 0) {
      const count = 5;
      for (var dash = 0; dash < count; dash++) {
        canvas.drawArc(
          ring,
          (dash / count) * 2 * pi - pi / 2,
          0.45 / count * 2 * pi,
          false,
          line(shape.dashes * 0.8, 1.6)..strokeCap = StrokeCap.butt,
        );
      }
    }
    if (shape.dot > 0) {
      canvas.drawCircle(middle, shape.dot, Paint()..color = color);
    }
    if (shape.bar > 0) {
      final half = Offset(1.5 * shape.bar, 0);
      canvas.drawLine(middle - half, middle + half, line(shape.bar * 4, 1.6));
    }
    if (shape.triangle > 0) {
      final grown = shape.triangle;
      final path = Path()
        ..moveTo(middle.dx, middle.dy - 5 * grown)
        ..lineTo(middle.dx + 5.2 * grown, middle.dy + 4 * grown)
        ..lineTo(middle.dx - 5.2 * grown, middle.dy + 4 * grown)
        ..close();
      canvas
        ..drawPath(path, Paint()..color = color)
        ..drawPath(path, line(grown * 4)..strokeJoin = StrokeJoin.round);
    }
    if (shape.cross > 0) {
      final arm = 3.5 * shape.cross;
      final paint = line(shape.cross * 4, 2.5);
      canvas
        ..drawLine(middle - Offset(arm, arm), middle + Offset(arm, arm), paint)
        ..drawLine(
          middle + Offset(-arm, arm),
          middle + Offset(arm, -arm),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_StatusPainter old) => old.from != from || old.to != to;
}
