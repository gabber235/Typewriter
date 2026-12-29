import "package:typewriter_panel/typewriter_panel.dart";

/// One side of a segment that a person can drag.
@immutable
class TimelineEdge {
  const TimelineEdge(this.id, {required this.atStart});

  final TimelineIdentifier id;
  final bool atStart;

  TimelineInteractionMode get mode => atStart
      ? TimelineInteractionMode.resizeStart
      : TimelineInteractionMode.resizeEnd;

  @override
  bool operator ==(Object other) =>
      other is TimelineEdge && other.id == id && other.atStart == atStart;

  @override
  int get hashCode => Object.hash(id, atStart);
}

/// The edge a person points at, with the [neighbour] it touches when dragging
/// it moves both.
@immutable
class TimelinePointedEdge {
  const TimelinePointedEdge(this.edge, {this.neighbour});

  final TimelineEdge edge;
  final TimelineEdge? neighbour;

  bool shows(TimelineEdge other) => other == edge || other == neighbour;

  @override
  bool operator ==(Object other) =>
      other is TimelinePointedEdge &&
      other.edge == edge &&
      other.neighbour == neighbour;

  @override
  int get hashCode => Object.hash(edge, neighbour);
}

/// Resizing one edge: what it does to its own segment and, when a person asks
/// for both, to the segment it touches.
@immutable
class TimelineResize {
  const TimelineResize(this.own, {this.neighbour});

  final TimelinePreview own;
  final TimelinePreview? neighbour;
}

extension TimelineEdges on TimelineData {
  TimelinePreview? edgePreview(TimelineEdge edge) =>
      edge.atStart ? resizeStartPreview(edge.id) : resizeEndPreview(edge.id);

  TimelineResize? resizeOf(TimelineEdge edge, TimelineLayoutResult layout) {
    final own = edgePreview(edge);
    if (own == null) return null;
    final neighbour = neighbourOf(edge, layout);
    return TimelineResize(
      own,
      neighbour: neighbour == null ? null : edgePreview(neighbour),
    );
  }

  /// The edge that [edge] touches: of the segment right before or after it in
  /// the same lane.
  TimelineEdge? neighbourOf(TimelineEdge edge, TimelineLayoutResult layout) {
    final segment = elementsById[edge.id];
    final lane = layout.placementsById[edge.id]?.lane;
    if (segment is! TimelineSegment || lane == null) return null;
    final siblings = switch (elementsById[segment.parentId]) {
      TimelineSegment(:final children) => children,
      _ =>
        tracks
            .firstWhere((track) => track.id == trackByElementId[edge.id])
            .elements,
    };
    final touching = siblings.whereType<TimelineSegment>().firstWhereOrNull(
      (other) =>
          other.id != edge.id &&
          layout.placementsById[other.id]?.lane == lane &&
          (edge.atStart
              ? other.endFrame + 1 == segment.startFrame
              : other.startFrame - 1 == segment.endFrame),
    );
    return touching == null
        ? null
        : TimelineEdge(touching.id, atStart: !edge.atStart);
  }

  /// Where the frames of [element] start to count on the whole timeline.
  int offsetOf(TimelineElement element) =>
      switch (elementsById[element.parentId]) {
        final parent? => offsetOf(parent) + parent.startFrame,
        null => 0,
      };
}
