import "package:typewriter_panel/typewriter_panel.dart";

/// Adds drag to a caller rendered keyframe while preserving its visual child.
///
/// Dragging starts a move preview, updates it in frame space, and commits or
/// cancels through [TimelineElementBuildData]. Selection and cue semantics stay
/// with the builder supplied by the feature caller.
class TimelineKeyframeSurface extends HookConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final totalDelta = useState(0.0);
    final keyframe = data.placed.element as TimelineKeyframe;
    final style = data.style;
    final controller = data.controller;

    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          totalDelta.value = 0;
          controller.startInteractionSession(
            previews: data.resolveMovePreviews(keyframe.id),
          );
          ref
              .read(currentInteractionModeProvider.notifier)
              .setMode(TimelineMoveMode());
        },
        onHorizontalDragUpdate: (details) {
          totalDelta.value += details.delta.dx;
          controller.updateInteraction(totalDelta.value);
        },
        onHorizontalDragCancel: () {
          controller.cancelInteraction();
          ref.read(currentInteractionModeProvider.notifier).normal();
        },
        onHorizontalDragEnd: (_) {
          data.onCommitPreview(controller.finishInteractionSession());
          ref.read(currentInteractionModeProvider.notifier).normal();
        },
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: style.keyframeSize,
            height: style.keyframeSize,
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
      ),
    );
  }
}
