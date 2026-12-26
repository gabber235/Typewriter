import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/doubles/rive.dart";

/// Rive animations play through the real Rive runtime, for stories in a
/// browser; widget tests keep the empty boxes, since their runner has no
/// native Rive library.
const Trait liveAnimations = _LiveAnimations();

/// Every Rive animation stays in [state], such as still loading.
Trait animationsStay(RiveState state) => _AnimationsStay(state);

const _slot = Slot("animations");

final class _LiveAnimations extends Trait {
  const _LiveAnimations();

  @override
  Slot get slot => _slot;

  @override
  String get description => "liveAnimations";

  @override
  void applyTo(WorldBuilder world) => world.animations = null;
}

final class _AnimationsStay extends Trait {
  const _AnimationsStay(this.state);

  final RiveState state;

  @override
  Slot get slot => _slot;

  @override
  String get description => "animationsStay(${state.runtimeType})";

  @override
  void applyTo(WorldBuilder world) => world.animations = FakeRive(state);
}
