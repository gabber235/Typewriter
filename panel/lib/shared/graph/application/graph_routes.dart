import "package:typewriter_panel/typewriter_panel.dart";

/// The lines of one graph, led around its elements.
///
/// It remembers every line until something near it changes. While a person holds
/// something only its own lines follow; the others wait until it has a place.
final class GraphRoutes {
  final _known =
      <String, ({GraphLineEnd from, GraphLineEnd to, List<Offset> path})>{};

  /// What stood in the way of lines the last time.
  var _stood = <GraphIdentifier, Rect>{};

  List<GraphPlacedEdge> place(GraphLayoutResult layout) {
    final cellSize = layout.data.cellSize;
    final router = GraphRouter(clearance: cellSize / 2);
    // What is only read, such as a caption, lies below the lines, and so does
    // what others lie on.
    final cards = [
      for (final placed in layout.placementsById.values)
        if (placed.element.blocks) placed,
    ];
    final stands = {for (final card in cards) card.id: card.bounds};
    // Only lines near these can need another way.
    final changed = [
      for (final MapEntry(key: id, value: bounds) in stands.entries)
        if (_stood[id] != bounds) ...[bounds, ?_stood[id]],
      for (final MapEntry(key: id, value: bounds) in _stood.entries)
        if (!stands.containsKey(id)) bounds,
    ];
    _stood = stands;
    final edges = <GraphPlacedEdge>[];
    for (final edge in layout.data.edges) {
      final source = layout.placementsById[edge.source];
      final target = layout.placementsById[edge.target];
      if (source == null || target == null) continue;
      final (from, to) = _endsOf(edge, source, target, layout.data);
      final path =
          edge.path
              ?.map((corner) => corner * cellSize)
              .toList(growable: false) ??
          _route(edge, from, to, router, cards, changed);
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
    return graphSpread(edges);
  }

  /// The lines of [layout], which only differs from the one with [lines] in what
  /// it holds.
  List<GraphPlacedEdge> follow(
    GraphLayoutResult layout,
    List<GraphPlacedEdge> lines,
  ) {
    final held = layout.movingIds;
    final cellSize = layout.data.cellSize;
    final router = GraphRouter(clearance: cellSize / 2);
    return [
      for (final line in lines)
        if (!held.contains(line.edge.source) &&
            !held.contains(line.edge.target))
          line
        else
          _following(line, layout, router),
    ];
  }

  GraphPlacedEdge _following(
    GraphPlacedEdge line,
    GraphLayoutResult layout,
    GraphRouter router,
  ) {
    final edge = line.edge;
    final source = layout.placementsById[edge.source]!;
    final target = layout.placementsById[edge.target]!;
    final (from, to) = _endsOf(edge, source, target, layout.data);
    final near = router.reach(from, to);
    return line.copyWith(
      source: source,
      target: target,
      sourcePoint: from.at,
      targetPoint: to.at,
      path: edge.path != null
          ? line.path
          : router.route(
              from: from,
              to: to,
              obstacles: [
                for (final placed in layout.paintOrder)
                  if (placed.element.blocks &&
                      placed.bounds.overlaps(near) &&
                      (!layout.movingIds.contains(placed.id) ||
                          placed.id == edge.source ||
                          placed.id == edge.target))
                    placed.bounds,
              ],
            ),
    );
  }

  static (GraphLineEnd, GraphLineEnd) _endsOf(
    GraphEdge edge,
    GraphPlacedElement source,
    GraphPlacedElement target,
    GraphData data,
  ) {
    final beside = [
      for (final other
          in data.elementsConnectedEdges[edge.source] ?? const <GraphEdge>[])
        if (other.runsAlong(edge)) other.id,
    ];
    final lane = beside.indexOf(edge.id) - (beside.length - 1) / 2;
    // Lines beside each other leave and arrive as far apart as handles are
    // wide, or evenly along a side that is too short for that.
    GraphLineEnd end(Rect bounds, EdgeSide side, double along) {
      final apart = min(
        GraphPlacedEdge.handleSize,
        side.lengthOn(bounds) / beside.length,
      );
      return GraphLineEnd(
        _point(bounds, side, along) + side.along * (lane * apart),
        side,
      );
    }

    return (
      end(source.bounds, edge.sourceSide, edge.sourceAt),
      end(target.bounds, edge.targetSide, 0.5),
    );
  }

  List<Offset> _route(
    GraphEdge edge,
    GraphLineEnd from,
    GraphLineEnd to,
    GraphRouter router,
    List<GraphPlacedElement> cards,
    List<Rect> changed,
  ) {
    final near = router.reach(from, to);
    final known = _known[edge.id];
    if (known != null &&
        known.from == from &&
        known.to == to &&
        !changed.any(near.overlaps)) {
      return known.path;
    }
    final obstacles = [
      for (final card in cards)
        if (card.bounds.overlaps(near)) card.bounds,
    ];
    final path = router.route(from: from, to: to, obstacles: obstacles);
    _known[edge.id] = (from: from, to: to, path: path);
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
