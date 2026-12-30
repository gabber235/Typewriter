import "package:flutter/physics.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// A value that follows its target like a weight on a spring.
final class Spring {
  const Spring(this.controller, {required this.still});

  final AnimationController controller;

  /// Whether motion is off, so the value jumps.
  final bool still;

  double get value => controller.value;

  /// Goes to [target], after holding still for [delay].
  void to(
    double target, {
    double stiffness = 1300,
    double damping = 42,
    Duration delay = Duration.zero,
  }) {
    if (still) {
      controller.value = target;
      return;
    }
    final motion = SpringSimulation(
      SpringDescription(mass: 1, stiffness: stiffness, damping: damping),
      controller.value,
      target,
      controller.velocity,
      snapToEnd: true,
    );
    controller.animateWith(
      delay == Duration.zero ? motion : _Delayed(motion, delay),
    );
  }
}

/// Holds a motion at its start for a while. A timer would outlive the widget.
final class _Delayed extends Simulation {
  _Delayed(this.motion, Duration delay)
    : seconds = delay.inMicroseconds / Duration.microsecondsPerSecond;

  final Simulation motion;
  final double seconds;

  @override
  double x(double time) => motion.x(max(0, time - seconds));

  @override
  double dx(double time) => time < seconds ? 0 : motion.dx(time - seconds);

  @override
  bool isDone(double time) => time >= seconds && motion.isDone(time - seconds);
}

/// A spring that starts at [at] and jumps when motion is off, or [still].
Spring useSpring({double at = 0, bool still = false}) => Spring(
  useAnimationController(
    lowerBound: double.negativeInfinity,
    upperBound: double.infinity,
    initialValue: at,
  ),
  still: still,
);

/// A spring that follows [target] each time it changes.
Spring useSpringTo(
  double target, {
  required bool still,
  double stiffness = 1300,
  double damping = 42,
}) {
  final spring = useSpring(at: target, still: still);
  final first = useRef(true);
  useEffect(() {
    if (first.value) {
      first.value = false;
    } else {
      spring.to(target, stiffness: stiffness, damping: damping);
    }
    return null;
  }, [target, still]);
  return spring;
}
