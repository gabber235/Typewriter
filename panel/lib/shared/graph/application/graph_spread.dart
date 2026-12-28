import "package:typewriter_panel/typewriter_panel.dart";

/// How far apart lines run beside each other.
const _apart = 8.0;

/// The most that all lines of one gap move aside together, so none of them
/// comes near a card.
const _most = 20.0;

/// Sets lines apart that run over each other in one gap. Those that leave from
/// one place or arrive at one keep their way together, since they read as one
/// that splits or joins.
List<GraphPlacedEdge> graphSpread(List<GraphPlacedEdge> lines) {
  final ways = <(bool, int), List<_Stretch>>{};
  for (final (index, line) in lines.indexed) {
    if (line.edge.path != null) continue;
    // The first and the last one stay where they meet their card.
    for (var at = 1; at < line.path.length - 2; at++) {
      final from = line.path[at];
      final to = line.path[at + 1];
      final upright = from.dx == to.dx;
      final where = upright ? from.dx : from.dy;
      final start = upright ? from.dy : from.dx;
      final end = upright ? to.dy : to.dx;
      (ways[(upright, where.round())] ??= []).add(
        _Stretch(line: index, at: at, start: start, end: end),
      );
    }
  }

  final moved = <int, Map<int, Offset>>{};
  for (final MapEntry(key: (upright, _), value: stretches) in ways.entries) {
    if (stretches.length < 2) continue;
    for (final together in _overlapping(stretches)) {
      final bundles = _bundles(together, lines);
      if (bundles.length < 2) continue;
      final apart = min(_apart, _most / (bundles.length - 1));
      final ordered = bundles.sortedBy<num>((it) => it.first.turn);
      for (final (place, bundle) in ordered.indexed) {
        final by = (place - (ordered.length - 1) / 2) * apart;
        for (final stretch in bundle) {
          (moved[stretch.line] ??= {})[stretch.at] = upright
              ? Offset(by, 0)
              : Offset(0, by);
        }
      }
    }
  }
  if (moved.isEmpty) return lines;
  return [
    for (final (index, line) in lines.indexed)
      switch (moved[index]) {
        null => line,
        final by => line.copyWith(
          path: [
            for (final (corner, at) in line.path.indexed)
              at +
                  (by[corner - 1] ?? Offset.zero) +
                  (by[corner] ?? Offset.zero),
          ],
        ),
      },
  ];
}

/// One straight part of a line, on the way it shares with others.
class _Stretch {
  const _Stretch({
    required this.line,
    required this.at,
    required this.start,
    required this.end,
  });

  final int line;
  final int at;
  final double start;
  final double end;

  double get low => min(start, end);
  double get high => max(start, end);

  /// Beside each other in this order, lines that go the same way do not cross.
  double get turn => end > start ? -start : start;
}

Iterable<List<_Stretch>> _overlapping(List<_Stretch> stretches) sync* {
  var group = <_Stretch>[];
  var reach = double.negativeInfinity;
  for (final stretch in stretches.sortedBy<num>((it) => it.low)) {
    if (stretch.low >= reach - 1 && group.isNotEmpty) {
      yield group;
      group = [];
      reach = double.negativeInfinity;
    }
    group.add(stretch);
    reach = max(reach, stretch.high);
  }
  if (group.isNotEmpty) yield group;
}

List<List<_Stretch>> _bundles(
  List<_Stretch> stretches,
  List<GraphPlacedEdge> lines,
) {
  final bundles = <List<_Stretch>>[];
  for (final stretch in stretches) {
    final line = lines[stretch.line];
    bool joins(_Stretch other) {
      final near = lines[other.line];
      return near.sourcePoint == line.sourcePoint ||
          near.targetPoint == line.targetPoint;
    }

    final own = bundles.where((bundle) => bundle.any(joins)).toList();
    bundles
      ..removeWhere(own.contains)
      ..add([...own.flattened, stretch]);
  }
  return bundles;
}
