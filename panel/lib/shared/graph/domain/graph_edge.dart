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

    /// The corners of the line in grid cells, from end to end, for a layout that
    /// leads its lines around the elements. Without it an arrow goes straight
    /// from [sourceSide] to [targetSide].
    List<Offset>? path,
  }) = _GraphEdge;

  const GraphEdge._();
}
