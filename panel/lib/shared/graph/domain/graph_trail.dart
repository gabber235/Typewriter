import "package:typewriter_panel/typewriter_panel.dart";

part "graph_trail.freezed.dart";

/// The way something took through a graph. While it shows, its elements and
/// lines are lit and the others step back.
@freezed
abstract class GraphTrail with _$GraphTrail {
  const factory GraphTrail({
    required Set<GraphIdentifier> elements,

    /// The identities of the [GraphEdge]s it went along.
    required Set<String> lines,
  }) = _GraphTrail;
}
