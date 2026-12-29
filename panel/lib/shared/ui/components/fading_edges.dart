import "package:typewriter_panel/typewriter_panel.dart";

/// Lets the list in [child] fade out where it goes on along [axis], instead of
/// cutting an item in half.
class FadingEdges extends HookWidget {
  const FadingEdges({
    required this.child,
    this.axis = Axis.vertical,
    super.key,
  });

  final Axis axis;

  final Widget child;

  static const _reach = 28.0;

  @override
  Widget build(BuildContext context) {
    final beyond = useState((before: 0.0, after: 0.0));
    bool follow(ScrollMetrics metrics, int depth) {
      if (depth == 0 && metrics.axis == axis) {
        beyond.value = (
          before: clampDouble(metrics.extentBefore / _reach, 0, 1),
          after: clampDouble(metrics.extentAfter / _reach, 0, 1),
        );
      }
      return false;
    }

    final (:before, :after) = beyond.value;
    // Only how solid it is counts for a mask.
    final solid = context.colors.contentPrimary;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (moved) => follow(moved.metrics, moved.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (moved) => follow(moved.metrics, moved.depth),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final across = axis == Axis.horizontal;
            final length = across ? bounds.width : bounds.height;
            final reach = clampDouble(_reach / max(1, length), 0, 0.5);
            return LinearGradient(
              begin: across ? Alignment.centerLeft : Alignment.topCenter,
              end: across ? Alignment.centerRight : Alignment.bottomCenter,
              colors: [
                solid.withValues(alpha: 1 - before),
                solid,
                solid,
                solid.withValues(alpha: 1 - after),
              ],
              stops: [0, reach, 1 - reach, 1],
            ).createShader(bounds);
          },
          child: child,
        ),
      ),
    );
  }
}
