import "package:typewriter_panel/typewriter_panel.dart";

/// The outline of [rect] as a hand draws it: with corners of [corner], and
/// sides that wander up to [sway] inside of it. The same place always gets the
/// same side, so it holds still.
Path drawnOutline(Rect rect, {required double corner, required double sway}) {
  final rounded = min(corner, rect.shortestSide / 2);
  final path = Path()..moveTo(rect.left + rounded, rect.top);
  void side(Offset from, Offset to, Offset inwards, double phase) {
    final way = to - from;
    final length = way.distance;
    final steps = (length / max(12, length / 100)).ceil();
    for (var step = 1; step <= steps; step++) {
      final at = length * step / steps;
      final wander =
          (2 + sin(at / 31 + phase) + sin(at / 73 + phase * 1.7)) / 4;
      // It meets the round corners without a kink.
      final open = clampDouble(min(at, length - at) / 24, 0, 1);
      final point =
          from + way * (step / steps) + inwards * wander * open * sway;
      path.lineTo(point.dx, point.dy);
    }
  }

  void turn(Offset to) => path.arcToPoint(to, radius: Radius.circular(rounded));

  final Rect(:left, :top, :right, :bottom) = rect;
  side(
    Offset(left + rounded, top),
    Offset(right - rounded, top),
    const Offset(0, 1),
    0.4,
  );
  turn(Offset(right, top + rounded));
  side(
    Offset(right, top + rounded),
    Offset(right, bottom - rounded),
    const Offset(-1, 0),
    2.1,
  );
  turn(Offset(right - rounded, bottom));
  side(
    Offset(right - rounded, bottom),
    Offset(left + rounded, bottom),
    const Offset(0, -1),
    3.3,
  );
  turn(Offset(left, bottom - rounded));
  side(
    Offset(left, bottom - rounded),
    Offset(left, top + rounded),
    const Offset(1, 0),
    5.2,
  );
  turn(Offset(left + rounded, top));
  return path..close();
}
