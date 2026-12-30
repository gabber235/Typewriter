import "package:typewriter_panel/typewriter_panel.dart";

/// How the lines of a tree get from where they stood to where they stand now,
/// so that nothing jumps when a folder opens or a page moves.
///
/// Everything is counted in lines. [progress] runs from 0 to 1. Lines that
/// come show from the first to the last while the lines below make room, and
/// lines that go disappear in the opposite order.
class OutlineMotion {
  OutlineMotion({
    required List<Object> before,
    required List<Object> after,
    required this.topBefore,
    required this.topAfter,
    required this.sight,
    this.moved = const {},
    OutlineMotion? interrupted,
    double at = 1,
  }) : _before = {for (final (index, key) in before.indexed) key: index},
       _after = {for (final (index, key) in after.indexed) key: index} {
    if (interrupted == null) return;
    // What was still on its way goes on from where it is.
    _starts = {
      for (final key in interrupted.leaving)
        key: (shift: 0, opacity: interrupted.leavesWith(key, at)),
      for (final key in _inSight(before, topBefore))
        key: (
          shift: interrupted.shiftOf(key, at),
          opacity: interrupted.opacityOf(key, at),
        ),
    };
  }

  /// The motion between two states of a tree, or null when a person would see
  /// nothing travel, such as when only the name of a folder changed.
  static OutlineMotion? between({
    required List<Object> before,
    required List<Object> after,
    required double topBefore,
    required double topAfter,
    required double sight,
    OutlineMotion? interrupted,
    double at = 1,
  }) {
    if (listEquals(before, after) || _onlyNames(before, after)) return null;
    return OutlineMotion(
      before: before,
      after: after,
      topBefore: topBefore,
      topAfter: topAfter,
      sight: sight,
      moved: _outOfOrder(before, after),
      interrupted: interrupted,
      at: at,
    );
  }

  /// Folders are known by their path, so another name makes another key.
  static bool _onlyNames(List<Object> before, List<Object> after) {
    if (before.length != after.length) return false;
    final known = before.toSet();
    for (final (index, key) in after.indexed) {
      if (key == before[index]) continue;
      final folders = key is String && before[index] is String;
      if (!folders || known.contains(key)) return false;
    }
    return true;
  }

  /// The fewest lines that changed places among the others, without those that
  /// only step past a neighbour.
  static Set<Object> _outOfOrder(List<Object> before, List<Object> after) {
    final places = {for (final (index, key) in before.indexed) key: index};
    final kept = [
      for (final key in after)
        if (places[key] case final place?) (key: key, place: place),
    ];
    // The longest row of lines that kept their order.
    final ends = <int>[];
    final previous = List.filled(kept.length, -1);
    for (var index = 0; index < kept.length; index++) {
      var low = 0;
      var high = ends.length;
      while (low < high) {
        final middle = (low + high) ~/ 2;
        kept[ends[middle]].place < kept[index].place
            ? low = middle + 1
            : high = middle;
      }
      if (low > 0) previous[index] = ends[low - 1];
      low == ends.length ? ends.add(index) : ends[low] = index;
    }
    final ordered = <int>{};
    for (var at = ends.lastOrNull ?? -1; at >= 0; at = previous[at]) {
      ordered.add(at);
    }
    return {
      for (final (index, line) in kept.indexed)
        if (!ordered.contains(index) &&
            (after.indexOf(line.key) - line.place).abs() > 2)
          line.key,
    };
  }

  /// How many lines were scrolled away above the sight, before and after.
  final double topBefore;
  final double topAfter;

  /// How many lines fit in the sight.
  final double sight;

  /// Lines a person put somewhere else. They do not travel across the others.
  final Set<Object> moved;

  final Map<Object, int> _before;
  final Map<Object, int> _after;
  Map<Object, ({double shift, double opacity})> _starts = const {};

  Iterable<Object> _inSight(List<Object> lines, double top) =>
      lines.skip(max(0, top.floor() - 1)).take(sight.ceil() + 2);

  int? _was(Object key) => moved.contains(key) ? null : _before[key];
  int? _is(Object key) => moved.contains(key) ? null : _after[key];

  /// A line never travels further than out of the sight.
  double _travel(int before, int after) =>
      ((before - topBefore) - (after - topAfter)).clamp(
        -(sight + 1),
        sight + 1,
      );

  /// How far from its place the line of [key] is, down is positive.
  double shiftOf(Object key, double progress) {
    final before = _was(key);
    final after = _is(key);
    if (before == null || after == null) return 0;
    final start = _travel(before, after) + (_starts[key]?.shift ?? 0);
    return start * (1 - progress);
  }

  /// How visible the line of [key] is in its place now.
  double opacityOf(Object key, double progress) {
    if (_after[key] == null) return 0;
    if (_was(key) != null) {
      final start = _starts[key]?.opacity ?? 1;
      return start + (1 - start) * progress;
    }
    return max(
      moved.contains(key) ? 0 : _starts[key]?.opacity ?? 0,
      _shown(_after, _was, key, topAfter, progress),
    );
  }

  /// The lines of before that the list no longer shows in the sight, although
  /// a person still saw them.
  late final List<Object> leaving = [
    for (final MapEntry(:key, value: at) in _before.entries)
      if (at - topBefore > -1 && at - topBefore < sight)
        if (_is(key) case final now?
            when now - topAfter > -1 && now - topAfter < sight)
          ...const <Object>[]
        else
          key,
  ];

  /// Where a [leaving] line is, counted from the top of the sight.
  double leavesAt(Object key, double progress) {
    final before = _before[key]!;
    final start = before - topBefore + (_starts[key]?.shift ?? 0);
    final after = _is(key);
    return after == null || moved.contains(key)
        ? start
        : start - _travel(before, after) * progress;
  }

  /// How visible a [leaving] line still is.
  double leavesWith(Object key, double progress) {
    final start = _starts[key]?.opacity ?? 1;
    return _is(key) != null
        ? start
        : start * _shown(_before, _is, key, topBefore, 1 - progress);
  }

  /// Whether the edge of the room that [progress] made has passed the line.
  double _shown(
    Map<Object, int> lines,
    int? Function(Object key) elsewhere,
    Object key,
    double top,
    double progress,
  ) {
    final run = _runs(lines, elsewhere)[key]!;
    final start = max(run.start.toDouble(), top);
    final room = min(run.end - start, sight + 1);
    if (room <= 0) return 1;
    // Lines pass each other while nothing can be read of the one below.
    final free = room * progress - (lines[key]! - start);
    return ((free - 0.4) / 0.6).clamp(0, 1).toDouble();
  }

  final _known =
      Map<Map<Object, int>, Map<Object, ({int start, int end})>>.identity();

  /// The neighbours each line that comes or goes does that with.
  Map<Object, ({int start, int end})> _runs(
    Map<Object, int> lines,
    int? Function(Object key) elsewhere,
  ) => _known.putIfAbsent(lines, () {
    final runs = <Object, ({int start, int end})>{};
    var run = <Object>[];
    void close(int end) {
      for (final key in run) {
        runs[key] = (start: end - run.length, end: end);
      }
      run = [];
    }

    for (final MapEntry(:key, value: at) in lines.entries) {
      elsewhere(key) == null ? run.add(key) : close(at);
    }
    close(lines.length);
    return runs;
  });
}
