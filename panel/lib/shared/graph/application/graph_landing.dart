import "package:typewriter_panel/typewriter_panel.dart";

/// What a person carries over a graph that does not have it yet.
@immutable
class GraphArrivals {
  const GraphArrivals({
    required this.cards,
    required this.held,
    this.grip = const Offset(0.5, 0.5),
    this.carrying = const {},
  });

  /// How large they are and how they stand to each other, wherever that is.
  final Map<GraphIdentifier, GraphGridRect> cards;

  /// The one under the pointer, one of [cards].
  final GraphIdentifier held;

  /// Where on it the pointer is, from 0 to 1 on each side.
  final Offset grip;

  /// Those of [cards] that others can lie on.
  final Set<GraphIdentifier> carrying;

  /// Where they would stand on a graph with [data] when the pointer is at
  /// [cell].
  Map<GraphIdentifier, GraphGridRect> landingAt(Offset cell, GraphData data) {
    final card = cards[held]!;
    final (dx, dy) = graphLanding(
      data,
      {
        for (final MapEntry(key: id, value: card) in cards.entries)
          if (!carrying.contains(id)) id: card,
      },
      (
        (cell.dx - grip.dx * card.width - card.x).round(),
        (cell.dy - grip.dy * card.height - card.y).round(),
      ),
    );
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

/// The whole cells to move [moving] by so that they cover nothing on [data]
/// but what they can lie on:
/// [wanted], the nearest free place to that, or [wanted] after all when there
/// is none near.
(int, int) graphLanding(
  GraphData data,
  Map<GraphIdentifier, GraphGridRect> moving,
  (int, int) wanted,
) {
  final others = [
    for (final element in data.elements)
      if (element.blocks && !moving.containsKey(element.id)) element.place,
  ];
  bool free(int dx, int dy) => moving.values.every(
    (card) => !others.any(card.translate(dx, dy).overlaps),
  );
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
