import "package:typewriter_panel/typewriter_panel.dart";

/// Side of an element where an edge enters or leaves the graph element.
///
/// The side also determines the axis and outward unit vector used by layout
/// and rendering code.
enum EdgeSide {
  top,
  bottom,
  left,
  right;

  Axis get axis {
    switch (this) {
      case EdgeSide.left:
      case EdgeSide.right:
        return Axis.horizontal;
      case EdgeSide.top:
      case EdgeSide.bottom:
        return Axis.vertical;
    }
  }

  /// The middle of this side of [bounds].
  Offset middleOf(Rect bounds) =>
      bounds.center + unitVector.scale(bounds.width / 2, bounds.height / 2);

  /// How long this side of [bounds] is.
  double lengthOn(Rect bounds) => switch (axis) {
    Axis.horizontal => bounds.height,
    Axis.vertical => bounds.width,
  };

  /// The direction this side runs in, down or to the right.
  Offset get along => switch (axis) {
    Axis.horizontal => const Offset(0, 1),
    Axis.vertical => const Offset(1, 0),
  };

  Offset get unitVector {
    switch (this) {
      case EdgeSide.top:
        return const Offset(0, -1);
      case EdgeSide.bottom:
        return const Offset(0, 1);
      case EdgeSide.left:
        return const Offset(-1, 0);
      case EdgeSide.right:
        return const Offset(1, 0);
    }
  }
}
