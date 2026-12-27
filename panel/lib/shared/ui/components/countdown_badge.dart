import "package:typewriter_panel/typewriter_panel.dart";

/// How much time is left until [endDate], or that there is no end.
///
/// The ring empties like the hand of a clock: over a week while days are left,
/// then over a day, over an hour, and over the last minute. The words only
/// count seconds once those matter.
///
/// The first tick after the end calls [onExpired] once. What is over then
/// belongs to the caller.
class CountdownBadge extends HookWidget {
  const CountdownBadge({required this.endDate, this.onExpired, super.key});

  final DateTime? endDate;
  final VoidCallback? onExpired;

  @override
  Widget build(BuildContext context) {
    final ends = endDate;
    final left = useState(ends?.difference(clock.now()));
    useTimer(1.seconds, (timer) {
      if (ends == null) return timer.cancel();
      left.value = ends.difference(clock.now());
      if (!left.value!.isNegative) return;
      timer.cancel();
      onExpired?.call();
    }, keys: [ends]);

    final colors = context.colors;
    final remaining = left.value;
    if (ends == null || remaining == null) {
      return _TimeLeft(
        label: "Never expires",
        ink: Surface.secondaryForegroundOf(context),
        mark: const Icon(Icons.all_inclusive_rounded, size: 14),
      );
    }
    if (remaining <= Duration.zero) {
      return _TimeLeft(
        label: "Expired",
        ink: Surface.secondaryForegroundOf(context),
        mark: const Icon(Icons.timer_off_outlined, size: 14),
      );
    }
    final urgency = switch (remaining) {
      <= const Duration(minutes: 1) => colors.contentDanger,
      <= const Duration(minutes: 5) => colors.contentWarning,
      _ => null,
    };
    return Semantics(
      label: "${_words(remaining)} left",
      excludeSemantics: true,
      child: _TimeLeft(
        label: _words(remaining),
        ink: urgency ?? Surface.foregroundOf(context),
        urgent: urgency != null,
        mark: TweenAnimationBuilder<double>(
          tween: Tween(end: _share(remaining)),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          builder: (context, share, _) => CustomPaint(
            size: const Size.square(14),
            painter: _RingPainter(
              share: share,
              color: IconTheme.of(context).color!,
            ),
          ),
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

  static double _share(Duration left) {
    final round = switch (left) {
      < const Duration(minutes: 1) => const Duration(minutes: 1),
      < const Duration(hours: 1) => const Duration(hours: 1),
      < const Duration(days: 1) => const Duration(days: 1),
      _ => const Duration(days: 7),
    };
    return min(1, left.inMilliseconds / round.inMilliseconds);
  }
}

class _TimeLeft extends StatelessWidget {
  const _TimeLeft({
    required this.label,
    required this.ink,
    required this.mark,
    this.urgent = false,
  });

  final String label;
  final Color ink;
  final Widget mark;

  /// Lies in its own color, so it draws the eye.
  final bool urgent;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: ink.withValues(alpha: urgent ? 0.14 : 0.07),
      borderRadius: context.shapes.smallBorderRadius,
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space2,
        vertical: context.spacing.space1,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: ink),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    ),
  );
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
