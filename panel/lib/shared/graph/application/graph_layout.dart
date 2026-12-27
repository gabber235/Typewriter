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
  }) = _GraphPlacedEdge;

  const GraphPlacedEdge._();

  /// Width and height of the space for a handle, in scene pixels.
  static const double handleSize = 20;

  /// The space for the edge's handle, around its middle.
  Rect get handleBounds => Rect.fromCenter(
    center: Offset.lerp(sourcePoint, targetPoint, 0.5)!,
    width: handleSize,
    height: handleSize,
  );
}

/// Immutable placement result for one graph snapshot.
///
/// [paintOrder] sorts nodes by priority for rendering. Visibility culling is a
/// presentation optimization and never changes the underlying snapshot.
class GraphLayoutResult {
  GraphLayoutResult({
    required this.data,
    required Map<GraphIdentifier, GraphPlacedElement> placementsById,
  }) : placementsById = Map.unmodifiable(placementsById),
       paintOrder = List.unmodifiable(
         placementsById.values.sortedBy((placed) => placed.element),
       );

  final GraphData data;
  final Map<GraphIdentifier, GraphPlacedElement> placementsById;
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
  List<GraphPlacedEdge> edgesFor(Iterable<GraphIdentifier> elementIds) {
    final edges = <String, GraphEdge>{};
    for (final id in elementIds) {
      for (final edge in data.elementsConnectedEdges[id] ?? const []) {
        edges[edge.id] = edge;
      }
    }

    return edges.values.map(_placeEdge).nonNulls.toList(growable: false);
  }

  /// The edges that have a handle, attached to [elementIds], with the handle in
  /// [viewport]. [overscan] and [retainedIds] are those of [visibleElements],
  /// for edges.
  Iterable<GraphPlacedEdge> visibleHandles(
    Iterable<GraphIdentifier> elementIds,
    Rect viewport, {
    double overscan = 0,
    Set<String> retainedIds = const {},
  }) {
    final cullingBounds = viewport.inflate(overscan);
    return edgesFor(elementIds).where(
      (placed) =>
          placed.edge.handle != null &&
          (retainedIds.contains(placed.edge.id) ||
              placed.handleBounds.overlaps(cullingBounds)),
    );
  }

  GraphPlacedEdge? _placeEdge(GraphEdge edge) {
    final source = placementsById[edge.source];
    final target = placementsById[edge.target];
    if (source == null || target == null) return null;

    final beside = data.elementsConnectedEdges[edge.source]!
        .where((other) => other.runsAlong(edge))
        .toList(growable: false);
    // Edges beside each other leave and arrive as far apart as handles are
    // wide, or evenly along a side that is too short for that.
    Offset point(Rect bounds, EdgeSide side) {
      final spacing = min(
        GraphPlacedEdge.handleSize,
        side.lengthOn(bounds) / beside.length,
      );
      final lane = beside.indexOf(edge) - (beside.length - 1) / 2;
      return side.middleOf(bounds) + side.along * (lane * spacing);
    }

    return GraphPlacedEdge(
      edge: edge,
      source: source,
      target: target,
      sourcePoint: point(source.bounds, edge.sourceSide),
      targetPoint: point(target.bounds, edge.targetSide),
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
