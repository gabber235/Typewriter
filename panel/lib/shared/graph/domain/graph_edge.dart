import "package:typewriter_panel/typewriter_panel.dart";

part "graph_edge.freezed.dart";

/// Directed visual connection between two [GraphElement] identities.
///
/// The endpoints may be absent from the current [GraphData] snapshot. Layout
/// omits such edges until both endpoint placements exist.
@freezed
abstract class GraphEdge with _$GraphEdge {
  const factory GraphEdge({
    required String id,
    required GraphIdentifier source,
    required GraphIdentifier target,
    required Color color,
    @Default(EdgeSide.right) EdgeSide sourceSide,
    @Default(EdgeSide.left) EdgeSide targetSide,

    /// How far along [sourceSide] the line leaves, from 0 to 1, for an element
    /// with more than one outlet.
    @Default(0.5) double sourceAt,

    /// What tells this line from the others of its element.
    String? label,

    /// The corners of the line in grid cells, from end to end, for a layout that
    /// leads its own lines. Without it the graph leads an arrow around the
    /// elements, from [sourceSide] to [targetSide].
    List<Offset>? path,

    /// Creates what stands in the middle of the line, by which a person
    /// reaches it.
    WidgetBuilder? handle,
  }) = _GraphEdge;

  const GraphEdge._();

  /// Whether [other] leaves and arrives where this edge does, so that they
  /// would be drawn over each other.
  bool runsAlong(GraphEdge other) =>
      source == other.source &&
      target == other.target &&
      sourceSide == other.sourceSide &&
      sourceAt == other.sourceAt &&
      targetSide == other.targetSide;
}
