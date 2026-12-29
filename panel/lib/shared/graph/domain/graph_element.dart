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

    /// Whether what lies on it goes along with it. It is drawn below the lines,
    /// and others stand on it, see [GraphCarriers].
    @Default(false) bool carries,

    /// How it is known on the [GraphMinimap], or null for one without a color
    /// of its own.
    Color? color,

    /// What stands for it when it is too small to read. Without one, the
    /// element itself shows at every size.
    GraphSketch? sketch,
  }) = _GraphElement;

  const GraphElement._();

  /// Whether others keep clear of it: lines go around it, and what is placed
  /// goes beside it.
  bool get blocks => takesFocus && !carries;

  /// The cells it covers.
  GraphGridRect get place =>
      GraphGridRect(x: x, y: y, width: width, height: height);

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
    if (carries != other.carries) return carries ? -1 : 1;
    // The smaller one lies on the larger one.
    if (carries) {
      final larger = (other.width * other.height).compareTo(width * height);
      if (larger != 0) return larger;
    }
    return priority.compareTo(other.priority);
  }
}
