import "package:typewriter_panel/typewriter_panel.dart";

/// Adds curve composition to Flutter tweens.
extension TweenExtension<T> on Tween<T> {
  /// Transforms animation progress through [curve] before evaluating this tween.
  Animatable<T> curved(Curve curve) {
    return chain(CurveTween(curve: curve));
  }
}

/// Reduced motion for what is timed.
extension MotionContext on BuildContext {
  /// How long something that takes [duration] may move, which is not at all
  /// when a person asked for less motion.
  Duration motion(Duration duration) =>
      MediaQuery.disableAnimationsOf(this) ? Duration.zero : duration;
}
