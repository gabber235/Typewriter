import "package:typewriter_panel/typewriter_panel.dart";

/// What a person means when they press [direction] on [from], or null when
/// nothing of [boxes] lies that way.
///
/// It only looks at where things are, so the same place always has the same
/// answer:
///
/// * Something lies that way when it begins where [from] ends. Reaching
///   further that way is not enough: a wide card below a button is below it.
/// * What is straight ahead wins from what lies aside.
/// * The nearest line of things straight ahead is taken, and in it the one that
///   is most in front of [from].
/// * With nothing straight ahead, the nearest row that has something is taken.
T? nearestInDirection<T>(
  Rect from,
  Map<T, Rect> boxes,
  TraversalDirection direction,
) {
  final start = _Placed.from(from, direction);
  final ahead = [
    for (final MapEntry(key: thing, value: box) in boxes.entries)
      if (_Placed.from(box, direction) case final placed
          when start.isBefore(placed))
        (thing: thing, box: box, placed: placed),
  ];
  if (ahead.isEmpty) return null;

  final straight = [
    for (final one in ahead)
      if (start.across.overlap(one.placed.across) > _touching) one,
  ];
  final vertical =
      direction == TraversalDirection.up ||
      direction == TraversalDirection.down;
  var line = straight.isNotEmpty ? straight : ahead;
  // Rows lie along the way of up and down, and across the way of left and
  // right.
  final byRow = straight.isEmpty && !vertical;
  double away(_Placed placed) => byRow
      ? start.across.gapTo(placed.across)
      : start.along.gapTo(placed.along);
  double aside(_Placed placed) => byRow
      ? start.along.gapTo(placed.along)
      : placed.across.gapToPoint(start.across.center);

  // Things in one line rarely begin at exactly the same pixel, so a line holds
  // all that begins before the middle of what is nearest.
  final reach = line
      .map((one) {
        final depth = byRow ? one.placed.across : one.placed.along;
        return away(one.placed) + depth.length / 2;
      })
      .reduce(min);
  line = [
    for (final one in line)
      if (away(one.placed) <= reach) one,
  ];
  return line.reduce((a, b) {
    for (final order in [
      aside(a.placed).compareTo(aside(b.placed)),
      away(a.placed).compareTo(away(b.placed)),
      start.across
          .centerGapTo(a.placed.across)
          .compareTo(start.across.centerGapTo(b.placed.across)),
      a.box.top.compareTo(b.box.top),
      a.box.left.compareTo(b.box.left),
    ]) {
      if (order != 0) return order < 0 ? a : b;
    }
    return a;
  }).thing;
}

/// Less than this is two things touching, not overlapping.
const _touching = 0.5;

/// A box seen along a direction, which grows the way a person moves.
@immutable
final class _Placed {
  const _Placed(this.along, this.across);

  factory _Placed.from(Rect box, TraversalDirection direction) {
    final wide = _Span(box.left, box.right);
    final high = _Span(box.top, box.bottom);
    return switch (direction) {
      TraversalDirection.right => _Placed(wide, high),
      TraversalDirection.left => _Placed(wide.turned, high),
      TraversalDirection.down => _Placed(high, wide),
      TraversalDirection.up => _Placed(high.turned, wide),
    };
  }

  final _Span along;
  final _Span across;

  bool isBefore(_Placed other) {
    final shared = along.overlap(other.along);
    if (shared <= _touching) return other.along.start > along.start;
    // Two that overlap a little are still next to each other, on the side where
    // they overlap least. One inside the other is not next to it.
    return other.along.start > along.start &&
        other.along.end > along.end &&
        shared < across.overlap(other.across);
  }
}

@immutable
final class _Span {
  const _Span(this.start, this.end);

  final double start;
  final double end;

  double get length => end - start;
  double get center => (start + end) / 2;
  _Span get turned => _Span(-end, -start);

  double overlap(_Span other) => min(end, other.end) - max(start, other.start);
  double gapTo(_Span other) => max(0, -overlap(other));
  double gapToPoint(double point) => max(0, max(start - point, point - end));
  double centerGapTo(_Span other) => (center - other.center).abs();
}
