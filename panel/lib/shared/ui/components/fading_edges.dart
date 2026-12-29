import "package:typewriter_panel/typewriter_panel.dart";

/// Lets the list in [child] fade out where it goes on, instead of cutting a row
/// in half.
class FadingEdges extends HookWidget {
  const FadingEdges({required this.child, super.key});

  final Widget child;

  static const _reach = 28.0;

  @override
  Widget build(BuildContext context) {
    final beyond = useState((above: 0.0, below: 0.0));
    bool follow(ScrollMetrics metrics, int depth) {
      if (depth == 0 && metrics.axis == Axis.vertical) {
        beyond.value = (
          above: clampDouble(metrics.extentBefore / _reach, 0, 1),
          below: clampDouble(metrics.extentAfter / _reach, 0, 1),
        );
      }
      return false;
    }

    final (:above, :below) = beyond.value;
    // Only how solid it is counts for a mask.
    final solid = context.colors.contentPrimary;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (moved) => follow(moved.metrics, moved.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (moved) => follow(moved.metrics, moved.depth),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final reach = clampDouble(_reach / max(1, bounds.height), 0, 0.5);
            return LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                solid.withValues(alpha: 1 - above),
                solid,
                solid,
                solid.withValues(alpha: 1 - below),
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
