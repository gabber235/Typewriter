import "package:typewriter_panel/typewriter_panel.dart";

/// How the time that is left is told, from calm to over.
enum _Phase { endless, days, hours, minutes, seconds, over }

/// How much of the time from [start] to [end] is left, or that it has no end.
///
/// The ring holds the whole time and only ever empties. The words only count
/// seconds once those matter, and the color warns before the end. Between all
/// of these the badge goes over smoothly.
///
/// The first tick after the end calls [onExpired] once. What is over then
/// belongs to the caller.
class CountdownBadge extends HookWidget {
  const CountdownBadge({
    required this.start,
    required this.end,
    this.onExpired,
    super.key,
  });

  final DateTime start;
  final DateTime? end;
  final VoidCallback? onExpired;

  static const _change = Duration(milliseconds: 600);

  @override
  Widget build(BuildContext context) {
    final end = this.end;
    final ticks = useState(0);
    useTimer(1.seconds, (timer) {
      if (end == null) return timer.cancel();
      ticks.value++;
      if (end.isAfter(clock.now())) return;
      timer.cancel();
      onExpired?.call();
    }, keys: [end]);

    final left = end?.difference(clock.now());
    final phase = switch (left) {
      null => _Phase.endless,
      <= Duration.zero => _Phase.over,
      < const Duration(minutes: 1) => _Phase.seconds,
      < const Duration(hours: 1) => _Phase.minutes,
      < const Duration(days: 1) => _Phase.hours,
      _ => _Phase.days,
    };
    final before = usePrevious(phase);
    final label = switch (phase) {
      _Phase.endless => "Never expires",
      _Phase.over => "Expired",
      _ => _words(left!),
    };
    final colors = context.colors;
    final urgency = switch (phase) {
      _Phase.seconds => colors.contentDanger,
      _Phase.minutes when left! <= const Duration(minutes: 5) =>
        colors.contentWarning,
      _ => null,
    };
    final calm = switch (phase) {
      _Phase.endless => Surface.secondaryForegroundOf(context),
      // What is left of the red of its last seconds.
      _Phase.over => Color.lerp(
        Surface.secondaryForegroundOf(context),
        colors.contentDanger,
        0.55,
      )!,
      _ => Surface.foregroundOf(context),
    };
    final change = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _change;

    return Semantics(
      label: phase == _Phase.endless || phase == _Phase.over
          ? label
          : "$label left",
      excludeSemantics: true,
      child: TweenAnimationBuilder(
        tween: ColorTween(end: urgency ?? calm),
        duration: change,
        curve: Curves.easeInOut,
        builder: (context, ink, mark) => TweenAnimationBuilder(
          // An urgent one lies in its own color, so it draws the eye. One that
          // is over lost its ground: it no longer does anything.
          tween: Tween<double>(
            end: phase == _Phase.over
                ? 0
                : urgency == null
                ? 0.07
                : 0.14,
          ),
          duration: change,
          builder: (context, fill, _) => DecoratedBox(
            decoration: BoxDecoration(
              color: ink!.withValues(alpha: fill),
              borderRadius: context.shapes.smallBorderRadius,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.space2,
                vertical: context.spacing.space1,
              ),
              child: IconTheme.merge(
                data: IconThemeData(color: ink, size: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    mark!,
                    const SizedBox(width: 6),
                    Flexible(
                      child: ButtonLabel(
                        text: label,
                        rippling: false,
                        // Every second would be too often.
                        typed: before != null && before != phase,
                        style: Theme.of(context).textTheme.labelSmall!.copyWith(
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        child: AnimatedSwitcher(
          duration: change,
          switchInCurve: const Interval(0.4, 1, curve: Curves.easeOutBack),
          switchOutCurve: const Interval(0.6, 1, curve: Curves.easeOut),
          transitionBuilder: (child, arrival) =>
              ScaleTransition(scale: arrival, child: child),
          child: switch (phase) {
            _Phase.endless => const Icon(
              Icons.all_inclusive_rounded,
              key: ValueKey("endless"),
            ),
            _Phase.over => const Icon(
              Icons.timer_off_outlined,
              key: ValueKey("over"),
            ),
            _ => TweenAnimationBuilder<double>(
              key: const ValueKey("ring"),
              tween: Tween(end: _share(left!, of: end!.difference(start))),
              duration: change,
              curve: Curves.easeInOut,
              builder: (context, share, _) => CustomPaint(
                size: const Size.square(14),
                painter: _RingPainter(
                  share: share,
                  color: IconTheme.of(context).color!,
                ),
              ),
            ),
          },
        ),
      ),
    );
  }

  static String _words(Duration left) {
    String two(int amount) => amount.toString().padLeft(2, "0");
    final hours = left.inHours.remainder(24);
    final minutes = left.inMinutes.remainder(60);
    final seconds = left.inSeconds.remainder(60);
    if (left.inDays > 0) {
      return hours == 0 ? "${left.inDays}d" : "${left.inDays}d ${hours}h";
    }
    if (left.inHours > 0) {
      return minutes == 0 ? "${hours}h" : "${hours}h ${two(minutes)}m";
    }
    if (left.inMinutes > 0) return "$minutes:${two(seconds)}";
    return "${seconds}s";
  }

  static double _share(Duration left, {required Duration of}) => of <= left
      ? 1
      : clampDouble(left.inMilliseconds / of.inMilliseconds, 0, 1);
}

final class _RingPainter extends CustomPainter {
  const _RingPainter({required this.share, required this.color});

  final double share;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const thick = 2.5;
    final ring = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.width - thick) / 2,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thick
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawOval(ring, line..color = color.withValues(alpha: 0.24))
      // What is left ends at the top, as on a clock that runs out.
      ..drawArc(
        ring,
        -pi / 2 + 2 * pi * (1 - share),
        2 * pi * share,
        false,
        line..color = color,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.share != share || old.color != color;
}
