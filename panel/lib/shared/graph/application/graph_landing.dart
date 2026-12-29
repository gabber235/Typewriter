import "package:typewriter_panel/typewriter_panel.dart";

/// What a person carries over a graph that does not have it yet.
@immutable
class GraphArrivals {
  const GraphArrivals({
    required this.cards,
    required this.held,
    this.grip = const Offset(0.5, 0.5),
  });

  /// How large they are and how they stand to each other, wherever that is.
  final Map<GraphIdentifier, GraphGridRect> cards;

  /// The one under the pointer, one of [cards].
  final GraphIdentifier held;

  /// Where on it the pointer is, from 0 to 1 on each side.
  final Offset grip;

  /// Where they would stand on a graph with [data] when the pointer is at
  /// [cell].
  Map<GraphIdentifier, GraphGridRect> landingAt(Offset cell, GraphData data) {
    final card = cards[held]!;
    final (dx, dy) = graphLanding(data, cards, (
      (cell.dx - grip.dx * card.width - card.x).round(),
      (cell.dy - grip.dy * card.height - card.y).round(),
    ));
    return cards.map((id, card) => MapEntry(id, card.translate(dx, dy)));
  }

  /// Where the hand has them when the pointer is at [cell], in cells.
  Map<GraphIdentifier, Rect> inHandAt(Offset cell) {
    final card = cards[held]!;
    final by =
        cell -
        Offset(card.x + grip.dx * card.width, card.y + grip.dy * card.height);
    return cards.map(
      (id, card) => MapEntry(
        id,
        Rect.fromLTWH(
          card.x + by.dx,
          card.y + by.dy,
          card.width.toDouble(),
          card.height.toDouble(),
        ),
      ),
    );
  }
}

/// The whole cells to move [moving] by so that they cover nothing on [data]:
/// [wanted], the nearest free place to that, or [wanted] after all when there
/// is none near.
(int, int) graphLanding(
  GraphData data,
  Map<GraphIdentifier, GraphGridRect> moving,
  (int, int) wanted,
) {
  final others = [
    for (final element in data.elements)
      if (element.takesFocus && !moving.containsKey(element.id))
        GraphGridRect(
          x: element.x,
          y: element.y,
          width: element.width,
          height: element.height,
        ),
  ];
  // One element may stand inside another, but not over its edge.
  bool holds(GraphGridRect outer, GraphGridRect inner) =>
      inner.x >= outer.x &&
      inner.y >= outer.y &&
      inner.right <= outer.right &&
      inner.bottom <= outer.bottom &&
      outer != inner;
  bool free(int dx, int dy) => moving.values.every((card) {
    final there = card.translate(dx, dy);
    return !others.any(
      (other) =>
          there.overlaps(other) && !holds(other, there) && !holds(there, other),
    );
  });
  if (free(wanted.$1, wanted.$2)) return wanted;
  final near = [
    for (var dx = -4; dx <= 4; dx++)
      for (var dy = -3; dy <= 3; dy++) (dx, dy),
  ].sortedBy<num>((it) => it.$1.abs() + it.$2.abs());
  for (final (dx, dy) in near) {
    if (free(wanted.$1 + dx, wanted.$2 + dy)) {
      return (wanted.$1 + dx, wanted.$2 + dy);
    }
  }
  return wanted;
}
