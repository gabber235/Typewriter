import "package:typewriter_panel/typewriter_panel.dart";

/// One line of the ruler that goes on through the rows.
@immutable
class TimelineTick {
  const TimelineTick(this.frame, {required this.shown, required this.large});

  final int frame;

  /// How far it came in, from 0 to 1.
  final double shown;

  /// How far it grew from a small line into a large one with its number.
  final double large;
}

/// The lines of a timeline at one zoom.
///
/// Every step divides the next, so a line never moves while a person zooms. It
/// comes in as a small one once there is room, and grows into a large one.
class TimelineGrid {
  TimelineGrid({
    required Iterable<int> steps,
    required double pixelsPerFrame,
    required double smallSpacing,
    required double largeSpacing,
  }) {
    double grown(int step, double from) => Curves.easeInOut.transform(
      ((step * pixelsPerFrame / from - 1) * 2).clamp(0, 1),
    );
    int? next;
    for (final step in steps.sorted((a, b) => b.compareTo(a))) {
      if (next != null && next % step != 0) continue;
      next = step;
      final shown = grown(step, smallSpacing);
      if (shown == 0) break;
      _steps.add((step, shown, grown(step, largeSpacing)));
    }
  }

  /// The steps with a line, from the largest.
  final _steps = <(int, double, double)>[];

  /// The lines from frame [first] to [last], each one once.
  Iterable<TimelineTick> between(int first, int last) sync* {
    if (_steps.isEmpty) return;
    final (finest, _, _) = _steps.last;
    for (var frame = first ~/ finest * finest; frame <= last; frame += finest) {
      final (_, shown, large) = _steps.firstWhere((it) => frame % it.$1 == 0);
      yield TimelineTick(frame, shown: shown, large: large);
    }
  }
}
