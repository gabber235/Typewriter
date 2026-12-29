import "package:typewriter_panel/typewriter_panel.dart";

part "graph_trail.freezed.dart";

/// The way something took through a graph. While it shows, the graph is an
/// X-ray film on which only this way glows.
@freezed
abstract class GraphTrail with _$GraphTrail {
  const factory GraphTrail({
    /// In the order it came by.
    required Map<GraphIdentifier, GraphGlow> elements,

    /// The identities of the [GraphEdge]s it went along
    /// in order, each with when it was led to its end, from 0 for the beginning
    /// of the way to 1 for the end of it.
    required Map<String, double> lines,
  }) = _GraphTrail;

  const GraphTrail._();

  /// The trail on its way from [before] to [now], as far as [turned]. The lines
  /// are there at once, so light reaches an element along them.
  static GraphTrail between(GraphTrail before, GraphTrail now, double turned) {
    if (turned >= 1) return now;
    return now.copyWith(
      elements: {
        for (final MapEntry(key: id, value: glow) in before.elements.entries)
          if (!now.elements.containsKey(id))
            id: glow.copyWith(shows: glow.shows * (1 - turned), alive: false),
        for (final MapEntry(key: id, value: glow) in now.elements.entries)
          id: switch (before.elements[id]) {
            final before? => glow.copyWith(
              heat: lerpDouble(before.heat, glow.heat, turned)!,
              shows: lerpDouble(before.shows, glow.shows, turned)!,
            ),
            null => glow.copyWith(shows: glow.shows * turned),
          },
      },
    );
  }
}

/// How an element of a [GraphTrail] glows.
@freezed
abstract class GraphGlow with _$GraphGlow {
  const factory GraphGlow({
    /// From 0 for what is long over to 1 for the last of it.
    @Default(1.0) double heat,

    /// Whether it goes on now.
    @Default(false) bool alive,

    /// Whether it ended in a way a person must see.
    @Default(false) bool broken,

    /// How far the light has come into it.
    @Default(1.0) double shows,
  }) = _GraphGlow;
}
