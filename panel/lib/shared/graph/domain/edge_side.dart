import "package:typewriter_panel/typewriter_panel.dart";

/// Side of an element where an edge enters or leaves the graph element.
enum EdgeSide {
  top,
  bottom,
  left,
  right;

  bool get _upright => this == left || this == right;

  /// How long this side of [bounds] is.
  double lengthOn(Rect bounds) => _upright ? bounds.height : bounds.width;

  /// The direction this side runs in, down or to the right.
  Offset get along => _upright ? const Offset(0, 1) : const Offset(1, 0);
}
