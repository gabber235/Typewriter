import "package:typewriter_panel/typewriter_panel.dart";

/// Clips the top and bottom of a child, but not its sides, where a focus ring
/// may stick out.
class VerticalClipper extends CustomClipper<Rect> {
  const VerticalClipper({this.below = 0});

  /// How far the child may reach below itself, for rows on their way into a
  /// list that already has its new, lower height.
  final double below;

  static const _beside = 500.0;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-_beside, 0, size.width + _beside, size.height + below);

  @override
  bool shouldReclip(VerticalClipper oldClipper) => oldClipper.below != below;
}
