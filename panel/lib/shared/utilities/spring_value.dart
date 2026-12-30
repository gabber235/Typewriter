import "package:typewriter_panel/typewriter_panel.dart";

/// A mutable damped spring used to animate a scalar toward a target.
///
/// The owning controller updates the value by calling [tick] each frame. Set
/// [target] to animate. Assigning a different [value] updates both current and
/// target values but preserves velocity; assigning the current value does
/// nothing.
class SpringValue {
  SpringValue({required double value}) : _value = value, target = value;

  static const double epsilon = 0.001;
  static const _stiffness = 300.0;
  static const _damping = 25.0;

  /// The longest step it takes at once, in seconds. From 60 ms it would swing
  /// further away from its target with every step.
  static const _longestStep = 0.02;

  /// By then it is at rest, however long nothing was drawn.
  static const _longestTime = 2.0;

  double _value;
  double target;
  double _velocity = 0;

  /// The current simulated value.
  double get value => _value;
  set value(double value) {
    if (value == _value) return;
    _value = value;
    target = value;
  }

  /// Whether another frame is needed to settle within [epsilon].
  bool get isAnimating {
    return (value - target).abs() > epsilon || _velocity.abs() > epsilon;
  }

  /// Advances the spring by [delta] and returns the new current value.
  ///
  /// The simulation is frame driven. Callers own scheduling and should avoid
  /// passing a negative duration.
  double tick(Duration delta) {
    final time = min(delta.inMicroseconds / 1000000, _longestTime);
    final steps = (time / _longestStep).ceil();
    for (var step = 0; step < steps; step++) {
      final acceleration = _stiffness * (target - value) - _damping * _velocity;
      _velocity += acceleration * time / steps;
      _value += _velocity * time / steps;
    }
    return _value;
  }
}
