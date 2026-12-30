import "package:flutter/physics.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// The motion that shows a button at work, counted in beats. It keeps its rhythm
/// for as long as the work takes, and calms down instead of stopping midway.
final class ButtonWave {
  const ButtonWave._(this._beat, this._force);

  final AnimationController _beat;
  final AnimationController _force;

  Listenable get listenable => Listenable.merge([_beat, _force]);

  /// How many beats have passed since the work began.
  double get beat => _beat.value;

  /// How much of the motion shows, from zero to one.
  double get force => _force.value;

  bool get rests => force == 0;

  /// How letter [index] of a text stands in the wave, which reaches the first
  /// letter [after] some beats.
  ({double lift, double opacity}) letter(int index, {double after = 0}) {
    final since = beat - after - index * 0.07;
    final height = since < 0 ? 0.0 : max(0.0, sin(2 * pi * since));
    return (lift: height * force, opacity: 1 - 0.4 * (1 - height) * force);
  }
}

/// A wave that runs while [active], and never with reduced motion. One that goes
/// on with another wave tells how long that one [ran].
ButtonWave useButtonWave({required bool active, Duration ran = Duration.zero}) {
  const beatsPerSecond = 1 / 1.15;
  const rises = Duration(milliseconds: 180);
  final beat = useAnimationController(
    lowerBound: double.negativeInfinity,
    upperBound: double.infinity,
    initialValue: ran.inMicroseconds / 1e6 * beatsPerSecond,
  );
  final force = useAnimationController(
    duration: rises,
    initialValue: min(1, ran.inMicroseconds / rises.inMicroseconds),
  );
  final moves = active && !MediaQuery.disableAnimationsOf(useContext());
  useEffect(() {
    var current = true;
    if (moves) {
      final first = force.isCompleted ? beat.value : 0.0;
      beat.animateWith(
        GravitySimulation(0, first, double.infinity, beatsPerSecond),
      );
      force.forward();
    } else if (!force.isDismissed) {
      force.reverse().whenComplete(() {
        if (current) beat.stop();
      });
    }
    return () => current = false;
  }, [moves]);
  return ButtonWave._(beat, force);
}

/// Lets an icon leap for as long as its button is [active]: it crouches, jumps
/// and lands on its feet, once every beat.
///
/// On its own the icon makes a full turn. [besideLabel] it jumps lower and only
/// swings, since the letters move too.
class ButtonLeap extends HookWidget {
  const ButtonLeap({
    required this.active,
    required this.size,
    required this.child,
    this.besideLabel = false,
    super.key,
  });

  final bool active;
  final bool besideLabel;

  /// The side of the icon, which the height of the leap follows.
  final double size;
  final Widget child;

  static const _jumps = 0.18;
  static const _lands = 0.62;

  /// How flat the icon is through a beat. Below zero it is stretched.
  static final _squash = TweenSequence<double>([
    _bend(0, 0.24, 14, Curves.easeOutCubic),
    _bend(0.24, -0.16, 6, Curves.easeIn),
    _bend(-0.16, 0, 20, Curves.easeOut),
    _bend(0, -0.1, 20, Curves.easeIn),
    _bend(-0.1, 0.22, 7, Curves.easeOut),
    _bend(0.22, -0.06, 11, Curves.easeInOut),
    _bend(-0.06, 0, 10, Curves.easeInOut),
    TweenSequenceItem(tween: ConstantTween(0), weight: 12),
  ]);

  /// How far the icon leans beside a label: back as it crouches, over in the
  /// air, and a wobble once it landed.
  static final _swing = TweenSequence<double>([
    _bend(0, -0.24, 18, Curves.easeOut),
    _bend(-0.24, 0.34, 24, Curves.easeInOut),
    _bend(0.34, -0.12, 22, Curves.easeInOut),
    _bend(-0.12, 0.05, 14, Curves.easeInOut),
    _bend(0.05, 0, 10, Curves.easeInOut),
    TweenSequenceItem(tween: ConstantTween(0), weight: 12),
  ]);

  static TweenSequenceItem<double> _bend(
    double from,
    double to,
    double weight,
    Curve curve,
  ) => TweenSequenceItem(
    tween: Tween(begin: from, end: to).chain(CurveTween(curve: curve)),
    weight: weight,
  );

  @override
  Widget build(BuildContext context) {
    final wave = useButtonWave(active: active);
    return AnimatedBuilder(
      animation: wave.listenable,
      child: child,
      builder: (context, child) {
        final now = wave.beat % 1;
        final flight = clampDouble((now - _jumps) / (_lands - _jumps), 0, 1);
        final height =
            4 *
            flight *
            (1 - flight) *
            size *
            (besideLabel ? 0.32 : 0.45) *
            wave.force;
        final turned = Curves.easeInOut.transform(flight);
        // Calming down finishes the turn to whichever side is nearest.
        final turn = lerpDouble(turned.roundToDouble(), turned, wave.force)!;
        final angle = besideLabel
            ? _swing.transform(now) * wave.force
            : 2 * pi * turn;
        final squash =
            _squash.transform(now) * (besideLabel ? 0.75 : 1) * wave.force;
        return Transform.translate(
          offset: Offset(0, -height),
          child: Transform.scale(
            scaleX: 1 + squash * 0.8,
            scaleY: 1 - squash,
            alignment: Alignment.bottomCenter,
            child: Transform.rotate(angle: angle, child: child),
          ),
        );
      },
    );
  }
}
