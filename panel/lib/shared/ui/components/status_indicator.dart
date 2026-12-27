import "package:typewriter_panel/typewriter_panel.dart";

/// How something that runs by itself is doing.
enum StatusTone {
  active,

  /// On its way to another state, such as starting or catching up.
  working,

  /// It runs, but not as it should.
  warning,
  error,
  offline;

  Color color(BuildContext context) => switch (this) {
    active => context.colors.online,
    working => context.colors.info,
    warning => context.colors.warning,
    error => context.colors.danger,
    offline => context.colors.offline,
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
                (tone == StatusTone.offline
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
      tone: StatusTone.offline,
      label: switch (seen?.compact) {
        null => "Never connected",
        final ago => "Last seen ${ago.toLowerCase()}",
      },
    );
  }
}

/// The mark of a [StatusTone]. Becoming active sends out one ripple.
class StatusMark extends HookWidget {
  const StatusMark({required this.tone, this.color, super.key});

  final StatusTone tone;
  final Color? color;

  static const size = 12.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final before = usePrevious(tone);
    final arrives = useAnimationController(
      duration: const Duration(milliseconds: 700),
      initialValue: 1,
    );
    useEffect(() {
      if (before != null && before != tone && !still) {
        unawaited(arrives.forward(from: 0));
      }
      return null;
    }, [tone]);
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
        tone: tone,
        color: color ?? tone.color(context),
        arrives: arrives,
        turns: turns,
      ),
    );
  }
}

final class _StatusPainter extends CustomPainter {
  _StatusPainter({
    required this.tone,
    required this.color,
    required this.arrives,
    required this.turns,
  }) : super(repaint: Listenable.merge([arrives, turns]));

  final StatusTone tone;
  final Color color;
  final Animation<double> arrives;
  final Animation<double> turns;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final fill = Paint()..color = color;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    final grown = 0.5 + 0.5 * Curves.easeOutBack.transform(arrives.value);
    switch (tone) {
      case StatusTone.active:
        final out = arrives.value;
        canvas
          ..drawCircle(
            middle,
            6 + 6 * (out < 1 ? out : 0),
            Paint()
              ..color = color.withValues(
                alpha: out < 1 ? 0.5 * (1 - out) : 0.22,
              ),
          )
          ..drawCircle(middle, 3.5 * grown, fill);
      case StatusTone.working:
        canvas
          ..drawCircle(
            middle,
            4.5,
            Paint()
              ..color = color.withValues(alpha: 0.28)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          )
          ..drawArc(
            Rect.fromCircle(center: middle, radius: 4.5),
            turns.value * 2 * pi - pi / 2,
            pi * 0.6,
            false,
            line,
          );
      case StatusTone.warning:
        final corner = Path()
          ..moveTo(middle.dx, middle.dy - 5 * grown)
          ..lineTo(middle.dx + 5.2 * grown, middle.dy + 4 * grown)
          ..lineTo(middle.dx - 5.2 * grown, middle.dy + 4 * grown)
          ..close();
        canvas
          ..drawPath(corner, fill)
          ..drawPath(corner, line..strokeJoin = StrokeJoin.round);
      case StatusTone.error:
        final arm = 3.5 * grown;
        canvas
          ..drawLine(
            middle - Offset(arm, arm),
            middle + Offset(arm, arm),
            line..strokeWidth = 2.5,
          )
          ..drawLine(
            middle + Offset(-arm, arm),
            middle + Offset(arm, -arm),
            line,
          );
      case StatusTone.offline:
        canvas.drawCircle(middle, 4 * grown, line);
    }
  }

  @override
  bool shouldRepaint(_StatusPainter old) =>
      old.tone != tone || old.color != color;
}
