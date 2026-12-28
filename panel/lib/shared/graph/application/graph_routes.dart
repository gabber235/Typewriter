import "package:typewriter_panel/typewriter_panel.dart";

/// The lines of one graph, led around its elements.
///
/// It remembers every line until something near it changes, so a graph can be
/// placed again on every frame of a drag. What a person holds is not in the way
/// of lines that do not hang on it: they wait until it has a place.
final class GraphRoutes {
  final _known = <String, ({List<Object> asked, List<Offset> path})>{};

  List<GraphPlacedEdge> place(GraphLayoutResult layout) {
    final cellSize = layout.data.cellSize;
    final router = GraphRouter(clearance: cellSize / 2);
    // What is only read, such as a caption, lies below the lines.
    final cards = [
      for (final placed in layout.placementsById.values)
        if (placed.element.takesFocus) placed,
    ];
    final edges = <GraphPlacedEdge>[];
    for (final edge in layout.data.edges) {
      final source = layout.placementsById[edge.source];
      final target = layout.placementsById[edge.target];
      if (source == null || target == null) continue;
      final from = GraphLineEnd(
        _point(source.bounds, edge.sourceSide, edge.sourceAt),
        edge.sourceSide,
      );
      final to = GraphLineEnd(
        _point(target.bounds, edge.targetSide, 0.5),
        edge.targetSide,
      );
      final path =
          edge.path
              ?.map((corner) => corner * cellSize)
              .toList(growable: false) ??
          _route(edge, from, to, layout, router, cards);
      edges.add(
        GraphPlacedEdge(
          edge: edge,
          source: source,
          target: target,
          sourcePoint: from.at,
          targetPoint: to.at,
          path: path,
        ),
      );
    }
    final still = {for (final placed in edges) placed.edge.id};
    _known.removeWhere((id, _) => !still.contains(id));
    return edges;
  }

  List<Offset> _route(
    GraphEdge edge,
    GraphLineEnd from,
    GraphLineEnd to,
    GraphLayoutResult layout,
    GraphRouter router,
    List<GraphPlacedElement> cards,
  ) {
    final near = router.reach(from, to);
    final obstacles = [
      for (final card in cards)
        if (card.bounds.overlaps(near) &&
            (!layout.movingIds.contains(card.id) ||
                card.id == edge.source ||
                card.id == edge.target))
          card.bounds,
    ];
    final asked = <Object>[from, to, ...obstacles];
    final known = _known[edge.id];
    if (known != null && listEquals(known.asked, asked)) return known.path;
    final path = router.route(from: from, to: to, obstacles: obstacles);
    _known[edge.id] = (asked: asked, path: path);
    return path;
  }

  static Offset _point(
    Rect bounds,
    EdgeSide side,
    double along,
  ) => switch (side) {
    EdgeSide.top => Offset(bounds.left + bounds.width * along, bounds.top),
    EdgeSide.bottom => Offset(
      bounds.left + bounds.width * along,
      bounds.bottom,
    ),
    EdgeSide.left => Offset(bounds.left, bounds.top + bounds.height * along),
    EdgeSide.right => Offset(bounds.right, bounds.top + bounds.height * along),
  };
}
