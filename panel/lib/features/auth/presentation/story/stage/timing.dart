part of "../story.dart";

const _soft = Curves.easeInOutCubic;
const _out = Curves.easeOutCubic;
const _in = Curves.easeInCubic;
const _over = Curves.easeOutBack;
const _even = Curves.linear;

/// How far a move that lasts [from] one moment [to] another is at [at].
double during(
  double at,
  double from,
  double to, [
  Curve curve = Curves.easeInOutCubic,
]) => at <= from
    ? 0
    : at >= to
    ? 1
    : curve.transform((at - from) / (to - from));

/// Goes along [marks], each a moment, what it is then, and how it gets there.
double along(double at, List<(double, double, Curve)> marks) {
  var (time, value, _) = marks.first;
  for (final (next, to, curve) in marks.skip(1)) {
    if (at < next) {
      return value + (to - value) * during(at, time, next, curve);
    }
    time = next;
    value = to;
  }
  return value;
}

/// Up and down again between two moments.
double bump(double at, double from, double to) =>
    at <= from || at >= to ? 0 : sin((at - from) / (to - from) * pi);

/// Shakes that die out after [since].
double shake(double at, double since, {double speed = 34, double lasts = 0.5}) {
  final time = at - since;
  if (time < 0 || time > lasts) return 0;
  final left = 1 - time / lasts;
  return sin(time * speed) * left * left;
}

double _mix(double from, double to, double t) => from + (to - from) * t;

/// One moment of a story.
class Take {
  const Take({required this.at, required this.life, required this.chosen});

  /// How many seconds into the story it is.
  final double at;

  /// The time that never stops, for what goes on all the time.
  final double life;

  /// Which answer was given, or will be if nobody gives one.
  final int chosen;
}
