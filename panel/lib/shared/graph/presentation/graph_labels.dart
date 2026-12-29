import "package:typewriter_panel/typewriter_panel.dart";

/// Places the labels of lines beside them, where they touch no line, arrow,
/// card or other label. A label without such a place has none.
///
/// It remembers the place of every line that did not change, so holding one card
/// only places the labels of its own lines again.
final class GraphLabels {
  /// How far a label stays from the middle of a line. An arrow is half as wide.
  static const _beside = 6.0;
  static const _pad = Size(8, 2);

  final _known = Map<GraphPlacedEdge, Rect?>.identity();
  var _seen = Set<GraphPlacedEdge>.identity();
  List<GraphPlacedEdge>? _lines;

  /// Where the labels of [lines] go, among [cards]. [measure] tells how large a
  /// text is.
  Map<GraphPlacedEdge, Rect?> place(
    List<GraphPlacedEdge> lines,
    Iterable<Rect> cards, {
    required Size Function(String label) measure,
  }) {
    if (identical(lines, _lines)) return _known;
    _lines = lines;
    final still = Set<GraphPlacedEdge>.identity()..addAll(lines);
    _known.removeWhere((line, _) => !still.contains(line));
    // A line that came or moved may cross a label that was there before it.
    final moved = [
      for (final line in lines)
        if (!_seen.contains(line)) ..._stretches(line),
    ];
    _seen = still;
    if (moved.isNotEmpty) {
      _known.removeWhere((_, area) => area != null && moved.any(area.overlaps));
    }
    final open = [
      for (final line in lines)
        if (line.edge.label != null && !_known.containsKey(line)) line,
    ];
    if (open.isEmpty) return _known;
    final taken = [for (final area in _known.values.nonNulls) area.inflate(2)];
    for (final line in open) {
      final words = measure(line.edge.label!);
      final size = Size(words.width + _pad.width, words.height + _pad.height);
      final near = line.bounds.inflate(size.width + 60);
      final inTheWay = [
        ...cards.where(near.overlaps).map((card) => card.inflate(2)),
        for (final other in lines)
          if (other.bounds.inflate(1).overlaps(near)) ..._stretches(other),
      ];
      final place = _places(line.path, size).firstWhereOrNull(
        (area) => !inTheWay.any(area.overlaps) && !taken.any(area.overlaps),
      );
      _known[line] = place;
      if (place != null) taken.add(place.inflate(2));
    }
    return _known;
  }

  static Iterable<Rect> _stretches(GraphPlacedEdge line) sync* {
    for (var i = 1; i < line.path.length; i++) {
      yield Rect.fromPoints(line.path[i - 1], line.path[i]).inflate(5);
    }
  }

  /// The places a label of [size] can have on [path], the best first: beside
  /// the longer one of the last two stretches, where only this line runs.
  static Iterable<Rect> _places(List<Offset> path, Size size) sync* {
    final stretches = [
      for (var i = path.length - 1; i > 0; i--) (path[i - 1], path[i]),
    ];
    double length((Offset, Offset) it) => (it.$2 - it.$1).distance;
    final last = stretches.take(2).sortedBy<num>((it) => -length(it));
    for (final (from, to) in last.followedBy(stretches.skip(2))) {
      final level = from.dy == to.dy;
      final aside = level
          ? Offset(0, -(size.height / 2 + _beside))
          : Offset(size.width / 2 + _beside, 0);
      for (final along in const [0.5, 0.3, 0.7]) {
        final at = Offset.lerp(from, to, along)!;
        for (final by in [aside, -aside]) {
          yield Rect.fromCenter(
            center: at + by,
            width: size.width,
            height: size.height,
          );
        }
      }
    }
    // Between two cards that almost touch there is only room over the gap.
    final (from, to) = last.first;
    for (final over in const [-1.0, 1.0]) {
      yield Rect.fromCenter(
        center: (from + to) / 2 + Offset(0, over * (size.height / 2 + 30)),
        width: size.width,
        height: size.height,
      );
    }
  }
}
