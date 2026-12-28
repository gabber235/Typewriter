import "package:typewriter_panel/typewriter_panel.dart";

/// When everything in the story happens, in seconds. The world, the words and
/// the editor all read it here, so they always tell the same at one moment.
abstract final class Beats {
  static const strike = 0.62;
  static const shadow = 0.95;
  static const recoil = 1.3;
  static const pipComes = 2.1;
  static const boo = 3.7;
  static const whisper = 5.0;
  static const asks = 6.7;
  static const chosen = 11.7;
  static const scare = 12.7;
  static const escape = 12.95;
  static const ticks = 15.3;
  static const glows = 18.2;
  static const opens = 18.9;
  static const cutscene = 20.5;

  /// The gate opens a little first, and all the way in the cutscene.
  static const rises = 21.3;
  static const chicken = 23.4;
  static const flaps = 24.5;
  static const mounts = 25.25;
  static const title = 27.0;
  static const charge = 29.7;
  static const feathers = 31.1;
  static const ends = 32.0;
}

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
