import "package:typewriter_panel/typewriter_panel.dart";

/// Finds where cards settle that come to a graph while nobody shows a place.
///
/// They keep how they stand to each other. What leads to them comes before them
/// and what they lead to after them, in line where there is room, else as near
/// as there is. Without links they settle near what a person looks at.
final class GraphSettling {
  const GraphSettling({required this.others, required this.links, this.near});

  /// What stands there already.
  final Map<GraphIdentifier, GraphGridRect> others;

  /// From what leads on to what follows, also between [others].
  final List<(GraphIdentifier, GraphIdentifier)> links;

  /// Where a person looks, in cells.
  final Offset? near;

  /// The free cells between two cards.
  static const _gap = 1;

  /// How far around a wish it looks, first near and then further.
  static const _reaches = [6, 16, 40];

  Map<GraphIdentifier, GraphGridRect> place(
    Map<GraphIdentifier, GraphGridRect> cards, {
    bool flowsDown = false,
  }) {
    if (cards.isEmpty) return cards;
    if (!flowsDown) return _across(cards);
    Map<GraphIdentifier, GraphGridRect> turned(
      Map<GraphIdentifier, GraphGridRect> cards,
    ) => cards.map((id, card) => MapEntry(id, _turned(card)));
    return turned(
      GraphSettling(
        others: turned(others),
        links: links,
        near: switch (near) {
          final at? => Offset(at.dy, at.dx),
          null => null,
        },
      )._across(turned(cards)),
    );
  }

  static GraphGridRect _turned(GraphGridRect card) => GraphGridRect(
    x: card.y,
    y: card.x,
    width: card.height,
    height: card.width,
  );

  Map<GraphIdentifier, GraphGridRect> _across(
    Map<GraphIdentifier, GraphGridRect> cards,
  ) {
    final bounds = cards.values.graphBounds!;
    final before = [
      for (final (from, to) in links)
        if ((others[from], cards[to]) case (final other?, final card?))
          (other: other, card: card),
    ];
    final after = [
      for (final (from, to) in links)
        if ((cards[from], others[to]) case (final card?, final other?))
          (other: other, card: card),
    ];
    final wishes = {
      for (final (:other, :card) in before)
        (other.right + _gap - card.x, other.y - card.y),
      for (final (:other, :card) in after)
        (other.x - _gap - card.right, other.y - card.y),
    };
    if (wishes.isEmpty) wishes.add(_unlinked(bounds));
    final lines = [
      for (final (from, to) in links)
        if ((others[from], others[to]) case (final from?, final to?)
            when from.y == to.y && to.x - from.right > _gap)
          GraphGridRect(
            x: from.right,
            y: from.y,
            width: to.x - from.right,
            height: from.height,
          ),
    ];

    /// How bad it is there. A step out of line costs more than one along it,
    /// and to stand on the wrong side of what is linked costs most.
    double cost((int, int) by) {
      if (before.isEmpty && after.isEmpty) {
        final (x, y) = wishes.first;
        return ((by.$1 - x).abs() + (by.$2 - y).abs()).toDouble();
      }
      var cost = 0.0;
      double along(int room) => room >= 0 ? room.toDouble() : 6.0 - room * 3;
      var left = 0;
      var right = 0;
      for (final (:other, :card) in before) {
        final room = card.x + by.$1 - other.right - _gap;
        left += room;
        cost += along(room) + (card.y + by.$2 - other.y).abs() * 1.5;
      }
      for (final (:other, :card) in after) {
        final room = other.x - _gap - card.right - by.$1;
        right += room;
        cost += along(room) + (card.y + by.$2 - other.y).abs() * 1.5;
      }
      for (final card in cards.values) {
        final there = card.translate(by.$1, by.$2);
        if (lines.any((line) => line.overlaps(there, gap: _gap))) cost += 6;
      }
      // In the middle between the two, when all the rest is the same.
      if (before.isNotEmpty && after.isNotEmpty) {
        cost += (left - right).abs() * 0.01;
      }
      return cost;
    }

    for (final reach in _reaches) {
      (int, int)? best;
      var least = double.infinity;
      for (final (x, y) in wishes.take(8)) {
        final around = GraphGridRect(
          x: bounds.x + x - reach - _gap,
          y: bounds.y + y - reach - _gap,
          width: bounds.width + (reach + _gap) * 2,
          height: bounds.height + (reach + _gap) * 2,
        );
        final near = [
          for (final other in others.values)
            if (other.overlaps(around)) other,
        ];
        for (var dy = -reach; dy <= reach; dy++) {
          for (var dx = -reach; dx <= reach; dx++) {
            final by = (x + dx, y + dy);
            // Below comes before above when both are as good.
            final bad = cost(by) + (dy < 0 ? 0.001 : 0);
            if (bad >= least || !_free(cards.values, near, by)) continue;
            least = bad;
            best = by;
          }
        }
      }
      if (best case (final x, final y)) {
        return cards.map((id, card) => MapEntry(id, card.translate(x, y)));
      }
    }
    final (x, y) = wishes.first;
    final placed = const GraphIncrementalPlacer().placeGroup(
      obstacles: others.values,
      group: cards.values.toList(),
      anchor: bounds.translate(x, y).center,
    );
    return Map.fromIterables(cards.keys, placed);
  }

  /// Beside the first card when nobody looked there yet.
  (int, int) _unlinked(GraphGridRect bounds) {
    final first = others.values
        .sortedByCompare(
          (it) => (it.x, it.y),
          (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
        )
        .firstOrNull;
    return switch ((near, first)) {
      (final at?, _) => (
        (at.dx - bounds.center.dx).round(),
        (at.dy - bounds.center.dy).round(),
      ),
      (null, final first?) => (first.x - bounds.x, first.y - bounds.y),
      (null, null) => (-bounds.x, -bounds.y),
    };
  }

  static bool _free(
    Iterable<GraphGridRect> cards,
    List<GraphGridRect> others,
    (int, int) by,
  ) => cards.every((card) {
    final there = card.translate(by.$1, by.$2);
    return !others.any((other) => there.overlaps(other, gap: _gap));
  });
}
