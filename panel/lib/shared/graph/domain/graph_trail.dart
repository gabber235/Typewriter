import "package:typewriter_panel/typewriter_panel.dart";

part "graph_trail.freezed.dart";

/// What lights up in a graph. While it shows, the graph is an X-ray film on
/// which only this glows.
///
/// There are two lights. An element that [holds] is lit as long as that is so,
/// and never moves. What happened in one of the [ways] flashes once and keeps
/// an outline. Light goes along a line only as one step leads to the next.
@freezed
abstract class GraphTrail with _$GraphTrail {
  const factory GraphTrail({
    required Map<GraphIdentifier, GraphGlow> elements,

    /// The identities of the [GraphEdge]s that something came along, each with
    /// how fresh that is, from 0 to 1.
    required Map<String, double> lines,

    /// The newest first.
    required List<GraphWay> ways,

    /// What moves the light, for somebody who goes through the time of it by
    /// hand. Without it light goes along what is new, by itself.
    GraphTrailMoves? light,

    /// The element that the view keeps in sight.
    GraphIdentifier? here,
  }) = _GraphTrail;

  const GraphTrail._();

  factory GraphTrail.of({
    Set<GraphIdentifier> holds = const {},
    List<GraphWay> ways = const [],
  }) {
    final elements = {for (final id in holds) id: const GraphGlow(steady: 1)};
    final lines = <String, double>{};
    for (final (rank, way) in ways.indexed) {
      final fresh = freshOf(rank);
      final by = way.steps.groupListsBy((step) => step.element);
      for (final MapEntry(key: element, value: steps) in by.entries) {
        final glow = elements[element] ?? const GraphGlow();
        // The newest way says how it went.
        if (glow.fresh > 0) continue;
        elements[element] = glow.copyWith(
          fresh: fresh,
          broken: steps.last.broken,
          comesIn: steps.any((step) => step.comesIn),
          goesOn: steps.any((step) => step.goesOn),
        );
      }
      for (final step in way.steps) {
        for (final line in step.lines) {
          lines.putIfAbsent(line, () => fresh);
        }
      }
    }
    return GraphTrail(elements: elements, lines: lines, ways: ways);
  }

  /// Whether nothing of the graph shows on it, now or a moment later.
  bool get isEmpty => elements.isEmpty && light == null;

  /// How fresh a way looks that has [rank] newer ones. It goes by their order
  /// and not by the time, so a graph does not change while nothing happens.
  static double freshOf(int rank) => switch (rank) {
    0 => 1,
    1 => 0.62,
    2 => 0.44,
    _ => 0.3,
  };

  /// The trail on its way from [before] to [now], as far as [turned].
  static GraphTrail between(GraphTrail before, GraphTrail now, double turned) {
    if (turned >= 1) return now;
    double turn(double from, double to) => lerpDouble(from, to, turned)!;
    return now.copyWith(
      elements: {
        for (final MapEntry(key: id, value: glow) in before.elements.entries)
          if (!now.elements.containsKey(id))
            id: glow.copyWith(
              steady: turn(glow.steady, 0),
              fresh: turn(glow.fresh, 0),
            ),
        for (final MapEntry(key: id, value: glow) in now.elements.entries)
          id: switch (before.elements[id]) {
            final before? => glow.copyWith(
              steady: turn(before.steady, glow.steady),
              fresh: turn(before.fresh, glow.fresh),
            ),
            null => glow.copyWith(
              steady: turn(0, glow.steady),
              fresh: turn(0, glow.fresh),
            ),
          },
      },
    );
  }
}

/// Where light is on a [GraphTrail] at this moment.
abstract interface class GraphTrailMoves implements Listenable {
  bool get moves;

  /// How long ago, in seconds, the light came to [element], below zero while it
  /// is on its way, or null when it stands there already.
  double? sinceArrival(GraphIdentifier element);

  /// Every line that light is on now, with how far it is. The tail still comes
  /// in from 1 to 1.5, when the head is there.
  Iterable<(String line, double gone)> get travels;
}

/// One way that something took through a graph.
@freezed
abstract class GraphWay with _$GraphWay {
  const factory GraphWay({
    /// Stays the same when the way is taken again.
    required String id,

    /// In the order they came.
    required List<GraphStep> steps,

    /// Another one each time it is taken anew.
    @Default("") String run,
  }) = _GraphWay;
}

@freezed
abstract class GraphStep with _$GraphStep {
  const factory GraphStep({
    /// Unique within its way.
    required String id,
    required GraphIdentifier element,

    /// The steps that led to it, and the lines they did that along.
    @Default(<String>{}) Set<String> after,
    @Default(<String>{}) Set<String> lines,

    /// Whether it ended in a way a person must see.
    @Default(false) bool broken,

    /// Whether the way came from outside the graph, or went on there.
    @Default(false) bool comesIn,
    @Default(false) bool goesOn,
  }) = _GraphStep;
}

/// How an element of a [GraphTrail] glows.
@freezed
abstract class GraphGlow with _$GraphGlow {
  const factory GraphGlow({
    /// How much of the light is on of what is so now.
    @Default(0.0) double steady,

    /// How clear the outline is of what happened, or 0 without one.
    @Default(0.0) double fresh,
    @Default(false) bool broken,
    @Default(false) bool comesIn,
    @Default(false) bool goesOn,
  }) = _GraphGlow;
}
