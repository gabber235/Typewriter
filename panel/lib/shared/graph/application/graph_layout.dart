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

    /// How far they are from their place, in scene pixels.
    @Default(Offset.zero) Offset moveOffset,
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

    /// The corners of the line in scene pixels, from end to end.
    required List<Offset> path,
    @Default(1.0) double presence,
  }) = _GraphPlacedEdge;

  const GraphPlacedEdge._();

  /// Width and height of the space for a handle, in scene pixels.
  static const double handleSize = 20;

  /// The space for the edge's handle, on the part that is only its own.
  Rect get handleBounds =>
      Rect.fromCenter(center: ownMiddle, width: handleSize, height: handleSize);

  Rect get bounds {
    if (path.isEmpty) return Rect.zero;
    var area = Rect.fromPoints(path.first, path.first);
    for (final corner in path) {
      area = area.expandToInclude(Rect.fromPoints(corner, corner));
    }
    return area;
  }

  // A line that goes straight up has no width of its own.
  bool isVisibleIn(Rect viewport) => bounds.inflate(1).overlaps(viewport);

  /// How far [point] is from the line.
  double distanceTo(Offset point) {
    var least = double.infinity;
    for (var i = 1; i < path.length; i++) {
      final from = path[i - 1];
      final way = path[i] - from;
      final along = way.distanceSquared == 0
          ? 0.0
          : clampDouble(
              ((point.dx - from.dx) * way.dx + (point.dy - from.dy) * way.dy) /
                  way.distanceSquared,
              0,
              1,
            );
      least = min(least, (from + way * along - point).distance);
    }
    return least;
  }

  /// The middle of the longer one of its last two stretches, where only this
  /// line runs and not one that shares its start.
  Offset get ownMiddle {
    if (path.length < 2) return path.firstOrNull ?? sourcePoint;
    (Offset, Offset) stretch(int end) => (path[end - 1], path[end]);
    double length((Offset, Offset) it) => (it.$2 - it.$1).distance;
    final last = stretch(path.length - 1);
    final before = path.length < 3 ? last : stretch(path.length - 2);
    final longer = length(before) > length(last) ? before : last;
    return (longer.$1 + longer.$2) / 2;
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
    this.movingIds = const {},
    GraphRoutes? routes,
    this._movingEdges,
  }) : _routes = routes ?? GraphRoutes(),
       _held = null,
       placementsById = Map.unmodifiable(placementsById),
       paintOrder = List.unmodifiable(
         placementsById.values.sortedBy((placed) => placed.element),
       );

  /// Only what is held stands elsewhere than in [_held].
  GraphLayoutResult._holding(
    GraphLayoutResult this._held, {
    required this.movingIds,
    required this.placementsById,
  }) : data = _held.data,
       _routes = _held._routes,
       _movingEdges = null,
       paintOrder = [
         for (final placed in _held.paintOrder) placementsById[placed.id]!,
       ];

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
    final edges = <String, GraphPlacedEdge>{
      for (final MapEntry(key: id, value: edge) in edgesBefore.entries)
        if (edge.presence * (1 - t) > 0)
          id: edge.copyWith(presence: edge.presence * (1 - t)),
    };
    for (final placed in to._allEdges) {
      final before = edgesBefore[placed.edge.id];
      final path = _pathBetween(before?.path, placed.path, t);
      edges[placed.edge.id] = placed.copyWith(
        source: placements[placed.source.id]!,
        target: placements[placed.target.id]!,
        sourcePoint: path.first,
        targetPoint: path.last,
        presence: before == null
            ? t
            : before.presence + (1 - before.presence) * t,
        path: path,
      );
    }
    return GraphLayoutResult(
      data: to.data,
      placementsById: placements,
      movingIds: to.movingIds,
      movingEdges: edges,
    );
  }

  /// This layout with those of [next] that are new in it, each where [from] has
  /// it already.
  GraphLayoutResult receiving(
    GraphLayoutResult next,
    Map<GraphIdentifier, Rect> from,
  ) {
    final arrived = {
      for (final MapEntry(key: id, value: bounds) in from.entries)
        if (!placementsById.containsKey(id))
          id: ?next.placementsById[id]?.copyWith(bounds: bounds),
    };
    return arrived.isEmpty
        ? this
        : GraphLayoutResult(
            data: data,
            placementsById: {...placementsById, ...arrived},
            movingIds: movingIds,
            movingEdges: {for (final edge in _allEdges) edge.edge.id: edge},
          );
  }

  /// This layout with [ids] held [by] so far from their place. Nothing else
  /// changes, so it is made on every move of a hand.
  GraphLayoutResult holding(Set<GraphIdentifier> ids, Offset by) =>
      GraphLayoutResult._holding(
        this,
        movingIds: ids,
        placementsById: UnmodifiableMapView({
          ...placementsById,
          for (final id in ids)
            if (placementsById[id] case final placed?)
              id: placed.copyWith(bounds: placed.bounds.shift(by)),
        }),
      );

  final GraphData data;
  final Map<GraphIdentifier, GraphPlacedElement> placementsById;

  /// What a person holds. The lines of the others stay as they are until it
  /// has a place.
  final Set<GraphIdentifier> movingIds;
  final GraphRoutes _routes;
  final GraphLayoutResult? _held;

  /// Whether what it shows is on its way or in a hand.
  bool get moves => _movingEdges != null || movingIds.isNotEmpty;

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

  /// Every line, whether it shows or not. It stays the same list as long as
  /// nothing changes.
  List<GraphPlacedEdge> get edges => _placedEdges;

  /// Whether it is on its way to another layout.
  bool get glides => _movingEdges != null;

  /// Resolves unique edges attached to [elementIds] for painting.
  ///
  /// Edges with an unresolved endpoint are omitted because no connection point
  /// can be calculated for them.
  ///
  /// A line can be long, so one that crosses [viewport] comes along when
  /// neither of its ends is among [elementIds].
  List<GraphPlacedEdge> edgesFor(
    Iterable<GraphIdentifier> elementIds, {
    Rect? viewport,
  }) {
    final moving = _movingEdges;
    if (moving != null) return moving.values.toList(growable: false);
    final attached = {
      for (final id in elementIds)
        for (final edge in data.elementsConnectedEdges[id] ?? const []) edge.id,
    };
    return [
      for (final placed in _placedEdges)
        if (attached.contains(placed.edge.id) ||
            (viewport != null && placed.isVisibleIn(viewport)))
          placed,
    ];
  }

  /// The edges with a handle in [area], and the [retained] ones wherever they
  /// are.
  Iterable<GraphPlacedEdge> visibleHandles(
    Rect area, {
    Set<String> retainedIds = const {},
  }) => _allEdges.where(
    (placed) =>
        placed.edge.handle != null &&
        (retainedIds.contains(placed.edge.id) ||
            placed.handleBounds.overlaps(area)),
  );

  late final List<GraphPlacedEdge> _placedEdges = switch (_held) {
    final held? => _routes.follow(this, held._placedEdges),
    null => _routes.place(this),
  };

  Iterable<GraphPlacedEdge> get _allEdges =>
      _movingEdges?.values ?? _placedEdges;

  /// Where a line of elements begins. Their names tell the places of a large
  /// graph apart when nothing else can be read.
  late final List<GraphPlacedElement> landmarks = () {
    final reached = {for (final edge in data.edges) edge.target};
    return [
      for (final placed in placementsById.values)
        if (placed.element.sketch != null &&
            !reached.contains(placed.id) &&
            data.elementsConnectedEdges.containsKey(placed.id))
          placed,
    ];
  }();

  /// What [placed] stands in, such as the card of a host with its parts, or
  /// null when it stands by itself.
  GraphPlacedElement? carrierOf(GraphPlacedElement placed) =>
      placed.element.priority == 0
      ? null
      : paintOrder.firstWhereOrNull(
          (other) =>
              other.element.priority < placed.element.priority &&
              other.element.place.contains(placed.element.place),
        );

  GraphPlacedEdge? edge(String id) =>
      _allEdges.firstWhereOrNull((placed) => placed.edge.id == id);

  /// A line that turns more often gets its new corners out of the middle of
  /// the other one.
  static List<Offset> _pathBetween(
    List<Offset>? from,
    List<Offset> to,
    double t,
  ) {
    if (from == null || from.isEmpty || to.isEmpty) return to;
    List<Offset> filled(List<Offset> corners, int count) {
      final half = corners.length ~/ 2;
      final middle = corners.length == 1
          ? corners.single
          : (corners[half - 1] + corners[half]) / 2;
      return [
        ...corners.take(half),
        for (var i = corners.length; i < count; i++) middle,
        ...corners.skip(half),
      ];
    }

    final count = max(from.length, to.length);
    final start = filled(from, count);
    final end = filled(to, count);
    return [for (var i = 0; i < count; i++) Offset.lerp(start[i], end[i], t)!];
  }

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
}

/// Converts grid coordinates and transient interaction state into pixel
/// placements used by the graph render surface.
class GraphLayoutEngine {
  const GraphLayoutEngine();

  /// Builds a placement result without changing [data].
  GraphLayoutResult build({
    required GraphData data,
    GraphInteractionPreview preview = const GraphInteractionPreview(),
    GraphRoutes? routes,
  }) {
    if (preview.movingIds.isNotEmpty) {
      return build(
        data: data,
        preview: preview.copyWith(movingIds: const {}),
        routes: routes,
      ).holding(preview.movingIds, preview.moveOffset);
    }
    final placements = <GraphIdentifier, GraphPlacedElement>{};

    for (final element in data.elements) {
      final resize = preview.resize?.id == element.id ? preview.resize : null;
      final width = resize?.width ?? element.width;

      final height = resize?.height ?? element.height;
      placements[element.id] = GraphPlacedElement(
        element: element,
        bounds: Rect.fromLTWH(
          element.x * data.cellSize,
          element.y * data.cellSize,
          width * data.cellSize,
          height * data.cellSize,
        ),
      );
    }

    return GraphLayoutResult(
      data: data,
      placementsById: placements,
      routes: routes,
    );
  }
}
