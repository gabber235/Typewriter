import "package:typewriter_panel/typewriter_panel.dart";

part "graph_linking.freezed.dart";

/// One place of an element where lines leave.
@freezed
abstract class GraphOutlet with _$GraphOutlet {
  const factory GraphOutlet({
    required GraphIdentifier element,

    /// Tells it from the other outlets of [element].
    required String key,

    /// What following it means, in the words of the creator.
    required String label,

    /// How far along the side of the element it is, from 0 to 1.
    @Default(0.5) double at,
  }) = _GraphOutlet;
}

/// What a person may do with the lines of a [Graph]. The owner of the content
/// answers it; the graph only draws and asks.
abstract interface class GraphLinking {
  /// The outlets of [element], the most used one first.
  List<GraphOutlet> outletsOf(GraphIdentifier element);

  /// The outlet that [line] leaves, or null for a line that cannot be changed.
  GraphOutlet? outletOf(GraphEdge line);

  /// The elements a line from [outlet] can lead to.
  Set<GraphIdentifier> targetsOf(GraphOutlet outlet);

  void connect(GraphOutlet outlet, GraphIdentifier target);

  /// Lets [line] lead to [target] from now on.
  void reroute(GraphEdge line, GraphIdentifier target);
  void cut(GraphEdge line);

  /// Lets a person choose something new that [outlet] leads to, which stands at
  /// [at], in cells of the grid. The choice opens at the global [pointer]. In
  /// [into], it comes between both ends of that line. Null when nothing new can
  /// follow.
  Future<void> Function(
    BuildContext context,
    GraphOutlet outlet,
    Offset at, {
    required Offset pointer,
    GraphEdge? into,
  })?
  get create;
}

/// The line under the pointer.
@freezed
abstract class GraphPointedLine with _$GraphPointedLine {
  const factory GraphPointedLine({
    required String id,

    /// Where the pointer came to it, in the scene.
    required Offset at,
  }) = _GraphPointedLine;
}

/// A line that a person draws: from [outlet], or [line] taken off its end.
@freezed
abstract class GraphLinkDraft with _$GraphLinkDraft {
  const factory GraphLinkDraft({
    required GraphOutlet outlet,
    required Set<GraphIdentifier> targets,

    /// Where the pointer is, in the scene.
    required Offset pointer,

    /// Where it is on the screen.
    @Default(Offset.zero) Offset global,
    GraphEdge? line,

    /// What the line would lead to now.
    GraphIdentifier? target,
  }) = _GraphLinkDraft;
}

/// The name of a link field as a creator reads it on a line.
String outletWords(String field) =>
    field.replaceAllMapped(RegExp("[A-Z]"), (it) => " ${it[0]!.toLowerCase()}");

/// Where on its side of the element the outlet [field] is, [among] all of them
/// as the type declares them. The first is where it goes when all is well: in
/// the middle, so a chain stays one straight line. The others share the part
/// over it, since a corner below is where an element is resized.
double outletPlace(String? field, {required List<String> among}) {
  final at = field == null ? 0 : among.indexOf(field);
  return at <= 0 ? 0.5 : 0.32 * at / among.length;
}
