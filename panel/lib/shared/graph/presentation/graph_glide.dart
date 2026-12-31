import "package:flutter/physics.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Leads what is on screen calmly to [target] when elements come, go or stand
/// somewhere else. While not [active] they stand in their new place at once,
/// such as under the hand of a person who moves them.
GraphLayoutResult useGraphGlide(
  GraphLayoutResult target, {
  required bool active,

  /// What was seen of the layout it leaves for the next.
  GraphLayoutResult Function(GraphLayoutResult layout, GraphLayoutResult next)?
  seen,
  Duration duration = const Duration(milliseconds: 520),
}) {
  final still = !active || MediaQuery.disableAnimationsOf(useContext());
  final clock = useAnimationController(initialValue: 1);
  final moved = useAnimation(clock);
  final from = useRef<GraphLayoutResult?>(null);
  final to = useRef(target);
  final starts = useRef(false);

  // The last bit of a spring is too small to see.
  double along() => starts.value ? 0 : (moved > 0.999 ? 1 : moved);
  GraphLayoutResult shown() => switch (from.value) {
    final before? when along() < 1 => GraphLayoutResult.between(
      before,
      to.value,
      along(),
    ),
    _ => to.value,
  };

  if (!identical(to.value, target)) {
    // The first elements arrive along with the page.
    final left = seen?.call(to.value, target) ?? to.value;
    if (still || left.placementsById.isEmpty) {
      from.value = null;
    } else if (!left.standsLike(target)) {
      from.value = along() < 1 && from.value != null ? shown() : left;
      if (!starts.value) {
        starts.value = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          starts.value = false;
          if (from.value == null) return;
          unawaited(clock.animateWith(_calm(duration)));
        });
      }
    }
    to.value = target;
  }
  return shown();
}

SpringSimulation _calm(Duration duration) => SpringSimulation(
  SpringDescription.withDurationAndBounce(duration: duration),
  0,
  1,
  0,
);
