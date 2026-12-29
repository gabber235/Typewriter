import "package:typewriter_panel/typewriter_panel.dart";

/// Adds drag to a caller rendered keyframe while preserving its visual child.
///
/// Selection and cue semantics stay with the builder supplied by the feature
/// caller.
class TimelineKeyframeSurface extends StatelessWidget {
  const TimelineKeyframeSurface({
    required this.data,
    required this.child,
    required this.fillColor,
    required this.outlineColor,
    required this.outlineWidth,
    super.key,
  });

  final TimelineElementBuildData data;
  final Widget child;
  final Color fillColor;
  final Color outlineColor;
  final double outlineWidth;

  @override
  Widget build(BuildContext context) {
    final size = min(data.style.keyframeSize, data.placed.rowHeight * 0.8);
    return TimelineDrag(
      data: data,
      mode: const TimelineMoveMode(),
      betweenOwners: true,
      start: () => switch (data.resolveMovePreview(data.element.id)) {
        final preview? => TimelineResize(preview),
        null => null,
      },
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: size,
          height: size,
          transform: Matrix4.rotationZ(pi / 4),
          transformAlignment: Alignment.center,
          decoration: BoxDecoration(
            color: fillColor,
            border: outlineWidth == 0
                ? null
                : Border.all(color: outlineColor, width: outlineWidth),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Transform.rotate(
            angle: -pi / 4,
            child: Center(child: IgnorePointer(child: child)),
          ),
        ),
      ),
    );
  }
}
