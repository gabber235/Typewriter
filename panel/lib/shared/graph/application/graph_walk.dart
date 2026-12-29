import "package:typewriter_panel/typewriter_panel.dart";

/// Walks along the lines of a graph and back, for a person who follows them
/// with the keyboard.
class GraphWalk {
  final _way = <(GraphIdentifier, GraphIdentifier)>[];
  final _taken = <(GraphIdentifier, bool), GraphIdentifier>{};

  /// Remembers that a person went [from] one element [to] another.
  void went(GraphIdentifier from, GraphIdentifier to) => _way.add((from, to));

  /// What a line of [from] leads to. Of several it takes the next one each
  /// time, so going back and on again sees all of them.
  GraphIdentifier? onward(GraphIdentifier from, Iterable<GraphEdge> lines) {
    final next = _next(from, [
      for (final line in lines)
        if (line.source == from) line.target,
    ], back: false);
    if (next != null) went(from, next);
    return next;
  }

  /// Where a person came from to [from], or else what leads there.
  GraphIdentifier? back(GraphIdentifier from, Iterable<GraphEdge> lines) {
    while (_way.isNotEmpty) {
      final (before, to) = _way.removeLast();
      if (to == from &&
          lines.any(
            (line) =>
                (line.source == before && line.target == from) ||
                (line.source == from && line.target == before),
          )) {
        return before;
      }
      _way.clear();
    }
    return _next(from, [
      for (final line in lines)
        if (line.target == from) line.source,
    ], back: true);
  }

  GraphIdentifier? _next(
    GraphIdentifier from,
    List<GraphIdentifier> ends, {
    required bool back,
  }) {
    if (ends.isEmpty) return null;
    final last = _taken[(from, back)];
    return _taken[(from, back)] =
        ends[(last == null ? 0 : ends.indexOf(last) + 1) % ends.length];
  }
}
