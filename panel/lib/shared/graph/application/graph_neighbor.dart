import "package:typewriter_panel/typewriter_panel.dart";

/// The element that lies in [direction] of [from], or null at the edge.
///
/// What lies straight ahead comes before something nearer that lies aside, and
/// what a line leads to comes before what only stands there. An
/// element inside another one is below its top, so going down enters it and
/// going up leaves it again. It reads the layout and not the widgets, so it
/// also finds what is too far away to be built.
GraphIdentifier? graphNeighbor(
  GraphLayoutResult layout,
  GraphIdentifier from,
  TraversalDirection direction,
) {
  final start = layout.placementsById[from]?.bounds;
  if (start == null) return null;
  final linked = {
    for (final edge in layout.data.elementsConnectedEdges[from] ?? const [])
      if (edge.source == from) edge.target else edge.source,
  };
  GraphIdentifier? best;
  var least = double.infinity;
  for (final placed in layout.placementsById.values) {
    if (placed.id == from || !placed.element.takesFocus) continue;
    final there = placed.bounds;
    final ahead = switch (direction) {
      TraversalDirection.up => start.top - there.top,
      TraversalDirection.down => there.top - start.top,
      TraversalDirection.left => start.left - there.left,
      TraversalDirection.right => there.left - start.left,
    };
    if (ahead <= 0) continue;
    final (aside, off) = switch (direction) {
      TraversalDirection.up || TraversalDirection.down => (
        max(0.0, max(there.left - start.right, start.left - there.right)),
        (there.left - start.left).abs(),
      ),
      TraversalDirection.left || TraversalDirection.right => (
        // Side by side, what begins at the same height is the neighbour.
        max(0.0, max(there.top - start.bottom, start.top - there.bottom)),
        (there.top - start.top).abs(),
      ),
    };
    final cost =
        (ahead + aside * 3 + off * 0.1) *
        (linked.contains(placed.id) ? 0.3 : 1);
    if (cost < least) {
      least = cost;
      best = placed.id;
    }
  }
  return best;
}
