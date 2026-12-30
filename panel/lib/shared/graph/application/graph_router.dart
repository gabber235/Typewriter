import "package:typewriter_panel/typewriter_panel.dart";

part "graph_router.freezed.dart";

/// Where a line meets a card, and the side it leaves or enters by.
@freezed
abstract class GraphLineEnd with _$GraphLineEnd {
  const factory GraphLineEnd(Offset at, EdgeSide side) = _GraphLineEnd;
}

/// Leads the lines of a graph around its cards, only level and upright.
///
/// It tries few shapes, from a straight line to one that goes around on both
/// ends, and takes the shortest with the fewest turns. The same places always
/// give the same line, so a line only moves when what is around it does.
final class GraphRouter {
  const GraphRouter({required this.clearance});

  /// How far a line goes out of a card before it turns. It keeps as far from
  /// cards it passes, and half of that where there is no other way.
  final double clearance;

  static const _turn = 40.0;
  static const _crossing = 100000.0;

  /// What every pixel costs that a line runs closer beside a card than it
  /// should. A turn is less than a card's length of that.
  static const _close = 0.6;

  /// Where a line between [from] and [to] can go. What lies outside does not
  /// change it.
  Rect reach(GraphLineEnd from, GraphLineEnd to) => Rect.fromPoints(
    from.at + _out(from.side) * clearance,
    to.at + _out(to.side) * clearance,
  ).inflate(clearance * 14);

  /// The corners from [from] to [to]. A card that holds both ends is their
  /// ground and not in the way.
  List<Offset> route({
    required GraphLineEnd from,
    required GraphLineEnd to,
    required Iterable<Rect> obstacles,
  }) {
    final gap = to.at - from.at;
    final ahead = gap.dx * _out(from.side).dx + gap.dy * _out(from.side).dy;
    final sideways = _out(from.side).dx != 0;
    final facing = _out(from.side) == -_out(to.side);
    if (facing && ahead <= 0 && _touch(from.at, to.at, obstacles)) {
      return _withoutStops([
        from.at,
        if (sideways)
          Offset(from.at.dx, to.at.dy)
        else
          Offset(to.at.dx, from.at.dy),
        to.at,
      ]);
    }
    // Ends that face each other over a small gap meet in the middle of it. With
    // a whole step out each would pass the other, and the line loop back.
    final clearance = ahead > 0 && facing
        ? min(this.clearance, ahead / 2)
        : this.clearance;
    final start = from.at + _out(from.side) * clearance;
    final end = to.at + _out(to.side) * clearance;
    final reach = this.reach(from, to);
    final near = [
      for (final card in obstacles)
        if (card.overlaps(reach) &&
            !(_holds(card, from.at) && _holds(card, to.at)))
          card.inflate(clearance / 2 - 0.5),
    ];
    final around = [for (final card in near) card.inflate(clearance / 2)];

    final straight = [from.at, to.at];
    if ((from.at.dx == to.at.dx || from.at.dy == to.at.dy) &&
        _leads(from, to.at) &&
        _leads(to, from.at) &&
        !near.any(
          (card) =>
              !card.contains(from.at) &&
              !card.contains(to.at) &&
              _meets(card, from.at, to.at),
        )) {
      return straight;
    }

    var least = double.infinity;
    var best = straight;
    void offer(List<Offset> between) {
      final corners = [start, ...between, end];
      var cost = 0.0;
      Offset? before;
      for (var i = 1; i < corners.length; i++) {
        final way = corners[i] - corners[i - 1];
        if (way == Offset.zero) continue;
        cost += way.distance;
        if (before != null && (before.dx == 0) != (way.dx == 0)) cost += _turn;
        before = way;
        if (cost >= least) return;
        for (final card in near) {
          if (_meets(card, corners[i - 1], corners[i])) cost += _crossing;
        }
        for (final card in around) {
          if (cost >= least) return;
          if (_meets(card, corners[i - 1], corners[i])) {
            cost += _beside(card, corners[i - 1], corners[i]) * _close;
          }
        }
      }
      if (cost >= least) return;
      least = cost;
      best = [from.at, ...corners, to.at];
    }

    // The first of equals wins: lines of one card turn at the same place right
    // after it, and look like one that splits.
    final columns = <double>{
      start.dx,
      end.dx,
      for (final card in around) ...[card.left - 0.5, card.right + 0.5],
      for (final card in near) ...[card.left - 1, card.right + 1],
    };
    final rows = <double>{
      start.dy,
      end.dy,
      for (final card in around) ...[card.top - 0.5, card.bottom + 0.5],
      for (final card in near) ...[card.top - 1, card.bottom + 1],
    };
    void upright() {
      for (final x in columns) {
        offer([Offset(x, start.dy), Offset(x, end.dy)]);
      }
    }

    void level() {
      for (final y in rows) {
        offer([Offset(start.dx, y), Offset(end.dx, y)]);
      }
    }

    if (_out(from.side).dx == 0) {
      level();
      upright();
    } else {
      upright();
      level();
    }
    if (least >= _crossing) {
      _goAround(start, end, columns, rows, offer);
    }
    return _withoutStops(best);
  }

  /// Also turns before and after the way across, for a crowded place.
  void _goAround(
    Offset start,
    Offset end,
    Set<double> columns,
    Set<double> rows,
    void Function(List<Offset>) offer,
  ) {
    List<double> near(Set<double> all, double at) =>
        all.sortedBy<num>((it) => (it - at).abs()).take(10).toList();
    final before = near(columns, start.dx);
    final after = near(columns, end.dx);
    for (final y in rows) {
      for (final first in before) {
        for (final last in after) {
          offer([
            Offset(first, start.dy),
            Offset(first, y),
            Offset(last, y),
            Offset(last, end.dy),
          ]);
        }
      }
    }
  }

  static Offset _out(EdgeSide side) => switch (side) {
    EdgeSide.left => const Offset(-1, 0),
    EdgeSide.right => const Offset(1, 0),
    EdgeSide.top => const Offset(0, -1),
    EdgeSide.bottom => const Offset(0, 1),
  };

  /// Whether [there] lies straight ahead of [end].
  static bool _leads(GraphLineEnd end, Offset there) {
    final way = there - end.at;
    final out = _out(end.side);
    return way.dx * out.dx + way.dy * out.dy > 0;
  }

  /// Whether [at] lies well inside of [card], and not only on its side.
  static bool _holds(Rect card, Offset at) => card.deflate(1).contains(at);

  static bool _meets(Rect card, Offset one, Offset other) =>
      min(one.dx, other.dx) < card.right &&
      max(one.dx, other.dx) > card.left &&
      min(one.dy, other.dy) < card.bottom &&
      max(one.dy, other.dy) > card.top;

  /// Whether the cards with an end at [one] and [other] touch or overlap. No line
  /// fits between those, and one around both would tell nothing.
  static bool _touch(Offset one, Offset other, Iterable<Rect> cards) {
    Iterable<Rect> at(Offset end) =>
        cards.where((card) => card.inflate(1).contains(end));
    return at(one).any(
      (its) =>
          at(other).any((card) => card != its && its.inflate(1).overlaps(card)),
    );
  }

  /// How long the way from [one] to [other] runs beside [card].
  static double _beside(Rect card, Offset one, Offset other) =>
      one.dy == other.dy
      ? min(card.right, max(one.dx, other.dx)) -
            max(card.left, min(one.dx, other.dx))
      : min(card.bottom, max(one.dy, other.dy)) -
            max(card.top, min(one.dy, other.dy));

  /// Leaves out the corners at which the line does not turn.
  static List<Offset> _withoutStops(List<Offset> corners) {
    final turns = <Offset>[];
    for (final corner in corners) {
      if (turns.isNotEmpty && turns.last == corner) continue;
      if (turns.length > 1) {
        final before = turns[turns.length - 2];
        final last = turns.last;
        if (before.dx == last.dx && last.dx == corner.dx ||
            before.dy == last.dy && last.dy == corner.dy) {
          turns.removeLast();
        }
      }
      turns.add(corner);
    }
    return turns;
  }
}
