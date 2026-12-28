import "package:typewriter_panel/typewriter_panel.dart";

part "graph_layout.freezed.dart";

/// Projects one exact drag payload into physical viewport coordinates.
/// A null controller value represents an idle graph.
@freezed
abstract class GraphDragSession with _$GraphDragSession {
  const factory GraphDragSession({
    required GraphDragPayload<GraphDragData> payload,
    required Offset globalPosition,
    required bool inside,
  }) = _GraphDragSession;

  const GraphDragSession._();

  GraphIdentifier get source => payload.value.graphId;
}

/// Transient geometry shown while a move or resize is still in progress.
///
/// It is derived from [GraphInteractionController] state and never mutates the
/// authoritative [GraphData] snapshot.
@freezed
abstract class GraphInteractionPreview with _$GraphInteractionPreview {
  const factory GraphInteractionPreview({
    @Default(<GraphIdentifier>{}) Set<GraphIdentifier> movingIds,
    @Default((0, 0)) (int, int) moveDelta,
    GraphResizePreview? resize,
  }) = _GraphInteractionPreview;
}

/// Transient dimensions for the element currently being resized.
@freezed
abstract class GraphResizePreview with _$GraphResizePreview {
  const factory GraphResizePreview({
    required GraphIdentifier id,
    required int width,
    required int height,
  }) = _GraphResizePreview;
}

/// A graph element with pixel bounds calculated from a snapshot and preview.
@freezed
abstract class GraphPlacedElement with _$GraphPlacedElement {
  const factory GraphPlacedElement({
    required GraphElement element,
    required Rect bounds,

    /// How much of it is there, from 0 to 1, while it comes or goes.
    @Default(1.0) double presence,
  }) = _GraphPlacedElement;

  const GraphPlacedElement._();

  GraphIdentifier get id => element.id;
  Offset get position => bounds.topLeft;

  /// Whether this placement intersects the supplied scene viewport.
  bool isVisibleIn(Rect viewport) => bounds.overlaps(viewport);
}

/// An edge whose endpoints and connection points have been resolved by
/// [GraphLayoutResult].
@freezed
abstract class GraphPlacedEdge with _$GraphPlacedEdge {
  const factory GraphPlacedEdge({
    required GraphEdge edge,
    required GraphPlacedElement source,
    required GraphPlacedElement target,
    required Offset sourcePoint,
    required Offset targetPoint,

    /// The corners of a led line in scene pixels, or null for a straight arrow.
    List<Offset>? path,
    @Default(1.0) double presence,
  }) = _GraphPlacedEdge;

  const GraphPlacedEdge._();

  bool isVisibleIn(Rect viewport) {
    final corners = path;
    if (corners == null || corners.isEmpty) return false;
    var area = Rect.fromPoints(corners.first, corners.first);
    for (final corner in corners) {
      area = area.expandToInclude(Rect.fromPoints(corner, corner));
    }
    // A line that goes straight up has no width of its own.
    return area.inflate(1).overlaps(viewport);
  }
}

/// Immutable placement result for one graph snapshot.
///
/// [paintOrder] sorts nodes by priority for rendering. Visibility culling is a
/// presentation optimization and never changes the underlying snapshot.
class GraphLayoutResult {
  GraphLayoutResult({
    required this.data,
    required Map<GraphIdentifier, GraphPlacedElement> placementsById,
    this._movingEdges,
  }) : placementsById = Map.unmodifiable(placementsById),
       paintOrder = List.unmodifiable(
         placementsById.values.sortedBy((placed) => placed.element),
       );

  /// What is on screen on the way from [from] to [to], at [t] from 0 to 1. What
  /// is in both moves, and the rest comes or goes in its place.
  factory GraphLayoutResult.between(
    GraphLayoutResult from,
    GraphLayoutResult to,
    double t,
  ) {
    final placements = {
      for (final MapEntry(key: id, value: placed)
          in from.placementsById.entries)
        if (!to.placementsById.containsKey(id) && placed.presence * (1 - t) > 0)
          id: placed.copyWith(presence: placed.presence * (1 - t)),
      for (final MapEntry(key: id, value: placed) in to.placementsById.entries)
        id: switch (from.placementsById[id]) {
          final before? => placed.copyWith(
            bounds: Rect.lerp(before.bounds, placed.bounds, t)!,
            presence: before.presence + (1 - before.presence) * t,
          ),
          null => placed.copyWith(presence: t),
        },
    };
    final edgesBefore = {for (final edge in from._allEdges) edge.edge.id: edge};
    final moving = GraphLayoutResult(data: to.data, placementsById: placements);
    final edges = <String, GraphPlacedEdge>{
      for (final MapEntry(key: id, value: edge) in edgesBefore.entries)
        if (edge.presence * (1 - t) > 0)
          id: edge.copyWith(presence: edge.presence * (1 - t)),
    };
    for (final edge in to.data.edges) {
      final placed = moving._placeEdge(edge);
      if (placed == null) continue;
      final before = edgesBefore[edge.id];
      edges[edge.id] = placed.copyWith(
        presence: before == null
            ? t
            : before.presence + (1 - before.presence) * t,
        path: _pathBetween(before?.path, placed.path, t),
      );
    }
    return GraphLayoutResult(
      data: to.data,
      placementsById: placements,
      movingEdges: edges,
    );
  }

  final GraphData data;
  final Map<GraphIdentifier, GraphPlacedElement> placementsById;

  /// The edges of a layout on its way to another one, which no snapshot holds.
  final Map<String, GraphPlacedEdge>? _movingEdges;
  final List<GraphPlacedElement> paintOrder;

  /// Returns placements intersecting [viewport], plus retained identifiers.
  ///
  /// [overscan] expands the culling rectangle in scene pixels. Retained nodes
  /// stay mounted even when outside it, which preserves focus and interaction
  /// continuity during viewport changes.
  Iterable<GraphPlacedElement> visibleElements(
    Rect viewport, {
    double overscan = 0,
    Set<String> retainedIds = const {},
  }) {
    assert(overscan >= 0);
    final cullingBounds = viewport.inflate(overscan);
    return paintOrder.where(
      (placed) =>
          retainedIds.contains(placed.id.id) ||
          placed.isVisibleIn(cullingBounds),
    );
  }

  /// Resolves unique edges attached to [elementIds] for painting.
  ///
  /// Edges with an unresolved endpoint are omitted because no connection point
  /// can be calculated for them.
  ///
  /// A led line can be long, so one that crosses [viewport] comes along when
  /// neither of its ends is among [elementIds].
  List<GraphPlacedEdge> edgesFor(
    Iterable<GraphIdentifier> elementIds, {
    Rect? viewport,
  }) {
    final moving = _movingEdges;
    if (moving != null) return moving.values.toList(growable: false);
    final edges = <String, GraphEdge>{};
    for (final id in elementIds) {
      for (final edge in data.elementsConnectedEdges[id] ?? const []) {
        edges[edge.id] = edge;
      }
    }

    return [
      ...edges.values.map(_placeEdge).nonNulls,
      if (viewport != null)
        for (final edge in data.edges)
          if (edge.path != null && !edges.containsKey(edge.id))
            if (_placeEdge(edge) case final placed?
                when placed.isVisibleIn(viewport))
              placed,
    ];
  }

  Iterable<GraphPlacedEdge> get _allEdges =>
      _movingEdges?.values ?? data.edges.map(_placeEdge).nonNulls;

  static List<Offset>? _pathBetween(
    List<Offset>? from,
    List<Offset>? to,
    double t,
  ) => from == null || to == null || from.length != to.length
      ? to
      : [for (var i = 0; i < to.length; i++) Offset.lerp(from[i], to[i], t)!];

  /// Whether everything stands where it stands in [other].
  bool standsLike(GraphLayoutResult other) {
    if (placementsById.length != other.placementsById.length) return false;
    for (final MapEntry(key: id, value: placed) in placementsById.entries) {
      final there = other.placementsById[id];
      if (there?.bounds != placed.bounds ||
          there?.presence != placed.presence) {
        return false;
      }
    }
    return true;
  }

  /// The area that holds every element, or null without any.
  Rect? get bounds => placementsById.values
      .map((placed) => placed.bounds)
      .fold<Rect?>(null, (all, one) => all?.expandToInclude(one) ?? one);

  GraphPlacedEdge? _placeEdge(GraphEdge edge) {
    final source = placementsById[edge.source];
    final target = placementsById[edge.target];
    if (source == null || target == null) return null;

    return GraphPlacedEdge(
      edge: edge,
      source: source,
      target: target,
      sourcePoint: _connectionPoint(source.bounds, edge.sourceSide),
      targetPoint: _connectionPoint(target.bounds, edge.targetSide),
      path: edge.path
          ?.map((corner) => corner * data.cellSize)
          .toList(growable: false),
    );
  }

  Offset get centerOfMass {
    final center = graphCenterOfMass(
      placementsById.values.map((placed) {
        final bounds = placed.bounds;
        return GraphGridRect(
          x: (bounds.left / data.cellSize).round(),
          y: (bounds.top / data.cellSize).round(),
          width: (bounds.width / data.cellSize).round(),
          height: (bounds.height / data.cellSize).round(),
        );
      }),
      cellSize: data.cellSize,
    );
    return center == null ? Offset.zero : center * data.cellSize;
  }

  static Offset _connectionPoint(Rect bounds, EdgeSide side) {
    return switch (side) {
      EdgeSide.top => Offset(bounds.center.dx, bounds.top),
      EdgeSide.bottom => Offset(bounds.center.dx, bounds.bottom),
      EdgeSide.left => Offset(bounds.left, bounds.center.dy),
      EdgeSide.right => Offset(bounds.right, bounds.center.dy),
    };
  }
}

/// Converts grid coordinates and transient interaction state into pixel
/// placements used by the graph render surface.
class GraphLayoutEngine {
  const GraphLayoutEngine();

  /// Builds a placement result without changing [data].
  GraphLayoutResult build({
    required GraphData data,
    GraphInteractionPreview preview = const GraphInteractionPreview(),
  }) {
    final placements = <GraphIdentifier, GraphPlacedElement>{};
    final (moveX, moveY) = preview.moveDelta;

    for (final element in data.elements) {
      final isMoving = preview.movingIds.contains(element.id);
      final resize = preview.resize?.id == element.id ? preview.resize : null;
      final x = element.x + (isMoving ? moveX : 0);
      final y = element.y + (isMoving ? moveY : 0);

      final width = resize?.width ?? element.width;

      final height = resize?.height ?? element.height;
      placements[element.id] = GraphPlacedElement(
        element: element,
        bounds: Rect.fromLTWH(
          x * data.cellSize,
          y * data.cellSize,
          width * data.cellSize,
          height * data.cellSize,
        ),
      );
    }

    return GraphLayoutResult(data: data, placementsById: placements);
  }
}
