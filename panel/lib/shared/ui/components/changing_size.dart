import "package:typewriter_panel/typewriter_panel.dart";

/// Follows the size of [child] calmly, so what stands next to it glides along.
///
/// With reduced motion it is only the child. An [AnimatedSize] without a
/// duration is no way to do that: it finishes while it is still being laid out,
/// which Flutter refuses.
class ChangingSize extends StatelessWidget {
  const ChangingSize({
    required this.duration,
    required this.alignment,
    required this.child,
    this.curve = Curves.easeInOutCubic,
    super.key,
  });

  final Duration duration;
  final Curve curve;

  /// The side of the child that stays where it is.
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSize(
          duration: duration,
          curve: curve,
          alignment: alignment,
          child: child,
        );
}
