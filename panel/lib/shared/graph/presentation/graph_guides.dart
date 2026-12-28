import "package:typewriter_panel/typewriter_panel.dart";

/// The lines that tell with which elements [slot] stands in line, at most one
/// upright and one level. Only what stands near counts: in a large graph
/// everything stands in line with something.
List<(Offset, Offset)> graphGuides(
  GraphLayoutResult layout,
  Rect slot, {
  required Set<GraphIdentifier> except,
}) {
  final near = slot.inflate(layout.data.cellSize * 8);
  Rect? above;
  Rect? beside;
  double away(Rect one) => (one.center - slot.center).distance;
  for (final placed in layout.placementsById.values) {
    if (except.contains(placed.id) || !placed.element.takesFocus) continue;
    final there = placed.bounds;
    if (!there.overlaps(near)) continue;
    if (there.left == slot.left &&
        (above == null || away(there) < away(above))) {
      above = there;
    }
    if (there.top == slot.top &&
        (beside == null || away(there) < away(beside))) {
      beside = there;
    }
  }
  return [
    if (above case final other?)
      (
        Offset(slot.left, min(slot.top, other.top)),
        Offset(slot.left, max(slot.bottom, other.bottom)),
      ),
    if (beside case final other?)
      (
        Offset(min(slot.left, other.left), slot.top),
        Offset(max(slot.right, other.right), slot.top),
      ),
  ];
}
