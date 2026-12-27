import "package:typewriter_panel/typewriter_panel.dart";

part "graph_edge.freezed.dart";

/// Directed visual connection between two [GraphElement] identities.
///
/// The endpoints may be absent from the current [GraphData] snapshot. Layout
/// omits such edges until both endpoint placements exist.
///
/// Several edges may connect the same two elements. They are placed beside each
/// other, and [handle] creates the widget in the middle of each, which is what a
/// person reaches the edge by.
@freezed
abstract class GraphEdge with _$GraphEdge {
  const factory GraphEdge({
    required String id,
    required GraphIdentifier source,
    required GraphIdentifier target,
    required Color color,
    @Default(EdgeSide.right) EdgeSide sourceSide,
    @Default(EdgeSide.left) EdgeSide targetSide,
    WidgetBuilder? handle,
  }) = _GraphEdge;

  const GraphEdge._();

  /// Whether [other] leaves and arrives where this edge does, so that they
  /// would be drawn over each other.
  bool runsAlong(GraphEdge other) =>
      source == other.source &&
      target == other.target &&
      sourceSide == other.sourceSide &&
      targetSide == other.targetSide;

  /// Whether [element] is either endpoint of this edge.
  bool connectsTo(GraphElement element) {
    return source == element.id || target == element.id;
  }
}
