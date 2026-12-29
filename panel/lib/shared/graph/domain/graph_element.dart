import "package:typewriter_panel/typewriter_panel.dart";

part "graph_element.freezed.dart";

/// The few strokes an element keeps seen from far away.
@freezed
abstract class GraphSketch with _$GraphSketch {
  const factory GraphSketch({
    required String label,
    required Color ground,

    /// The color of its name.
    required Color ink,

    /// The middle of the left end of its name on the element itself, and how
    /// large it is there. From there it grows as the rest goes away.
    required Offset labelAt,
    required double labelSize,

    /// Its outline.
    required ShapeBorder shape,

    /// The color of a dot on it that calls for a look, however far away.
    Color? mark,
  }) = _GraphSketch;
}

/// Renderable node in a [GraphData] snapshot.
///
/// Coordinates and dimensions are expressed in grid cells. [builder] creates
/// the widget at the node's current placement. Equality is identity based on
/// [id], so a node can be looked up and selected independently of its widget.
@Freezed(equal: false, toStringOverride: false)
abstract class GraphElement
    with _$GraphElement
    implements Comparable<GraphElement> {
  const factory GraphElement({
    required GraphIdentifier id,
    required int x,
    required int y,
    required int width,
    required int height,
    required WidgetBuilder builder,
    @Default(0) int priority,

    /// Whether the direction keys stop here. A caption is only read.
    @Default(true) bool takesFocus,

    /// How it is known on the [GraphMinimap], or null for one without a color
    /// of its own.
    Color? color,

    /// What stands for it when it is too small to read. Without one, the
    /// element itself shows at every size.
    GraphSketch? sketch,
  }) = _GraphElement;

  const GraphElement._();

  /// Whether this element is fully contained by [other] in grid coordinates.
  ///
  /// This is used when a drag begins on a containing element to include nested
  /// elements in the same move.
  bool inside(GraphElement other) {
    return x >= other.x &&
        x + width <= other.x + other.width &&
        y >= other.y &&
        y + height <= other.y + other.height;
  }

  @override
  String toString() =>
      "GraphElement(id: $id, x: $x, y: $y, width: $width, height: $height, priority: $priority)";

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (runtimeType != other.runtimeType) return false;
    return id == (other as GraphElement).id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  int compareTo(GraphElement other) {
    return priority.compareTo(other.priority);
  }
}
