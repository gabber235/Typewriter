import "package:typewriter_panel/typewriter_panel.dart";

/// Connects pointer navigation and visible element builders to [TimelinePlane].
///
/// Scroll and pinch gestures update the controller directly. Element widgets
/// receive only the visible overscanned projection, while drag gestures are
/// handled by their specialised surfaces and cannot pan the plane at once.
class TimelinePlaneSurface extends HookWidget {
  const TimelinePlaneSurface({
    required this.controller,
    required this.style,
    required this.viewport,
    required this.placement,
    required this.onCommitPreviews,
    required this.resolveMovePreview,
    required this.moveAt,
    required this.snappingFor,
    required this.resolveResize,
    required this.neighbourOf,
    required this.onPoint,
    super.key,
  });

  final TimelineController controller;
  final TimelineStyle style;
  final TimelineViewport viewport;
  final TimelinePlacementResult placement;
  final Future<void> Function() onCommitPreviews;
  final MoveTimelinePreview? Function(TimelineIdentifier id) resolveMovePreview;
  final TimelineMoveAt moveAt;
  final TimelineSnapping Function(TimelineIdentifier id) snappingFor;
  final TimelineResize? Function(TimelineEdge edge) resolveResize;
  final TimelineEdge? Function(TimelineEdge edge) neighbourOf;

  /// Tells which element the pointer moves on, or null when it leaves one.
  final ValueChanged<TimelineIdentifier?> onPoint;

  @override
  Widget build(BuildContext context) {
    final lastScale = useRef(1.0);
    final lastFocalPoint = useRef(Offset.zero);
    final lastPinch = useRef(1.0);

    void zoomAtPointer(double localDx, double scaleDelta) {
      controller.zoomAt(
        localDx: localDx,
        scaleDelta: scaleDelta,
        minPixelsPerFrame: style.minPixelsPerFrame,
        maxPixelsPerFrame: style.maxPixelsPerFrame,
        animate: false,
      );
    }

    void handlePointerSignal(PointerSignalEvent event) {
      if (event case PointerScaleEvent(:final scale, :final localPosition)) {
        return zoomAtPointer(localPosition.dx, scale);
      }
      if (event case PointerScrollEvent(
        :final scrollDelta,
        :final localPosition,
      )) {
        if (HeldCommands.zoomWithWheel.isHeld) {
          final scaleDelta = exp(-scrollDelta.dy * 0.0025);
          zoomAtPointer(localPosition.dx, scaleDelta);
          return;
        }
        controller.panBy(
          dx: scrollDelta.dx,
          dy: scrollDelta.dy,
          animate: false,
        );
      }
    }

    return ClipRect(
      child: Listener(
        onPointerSignal: handlePointerSignal,
        onPointerPanZoomStart: (_) => lastPinch.value = 1,
        onPointerPanZoomUpdate: (event) {
          controller.panBy(
            dx: -event.panDelta.dx,
            dy: -event.panDelta.dy,
            animate: false,
          );
          // The scale counts from where the fingers came down.
          final pinch = event.scale / lastPinch.value;
          lastPinch.value = event.scale;
          if (pinch != 1) zoomAtPointer(event.localPosition.dx, pinch);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (details) {
            lastScale.value = 1;
            lastFocalPoint.value = details.localFocalPoint;
          },
          onScaleUpdate: (details) {
            if (details.pointerCount < 2) return;
            final focalDelta = details.localFocalPoint - lastFocalPoint.value;
            lastFocalPoint.value = details.localFocalPoint;
            controller.panBy(
              dx: -focalDelta.dx,
              dy: -focalDelta.dy,
              animate: false,
            );

            final scaleDelta = details.scale / lastScale.value;
            lastScale.value = details.scale;
            zoomAtPointer(details.localFocalPoint.dx, scaleDelta);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (details) {
              if (controller.inPreview) return;
              controller.panBy(
                dx: -details.delta.dx,
                dy: -details.delta.dy,
                animate: false,
              );
            },
            child: FocusTraversalGroup(
              policy: TwoDFocusTraversalPolicy(
                requestFocusCallback: FollowsFocus.onlyFocus,
              ),
              child: TimelinePlane(
                placement: placement,
                viewport: viewport,
                style: style,
                guides: controller.motion.guides,
                guideColor: context.colors.selection,
                children: [
                  for (final placed in placement.visibleElements)
                    TimelinePlaneChild(
                      key: Key("TimelinePlaneChild-${placed.element.id}"),
                      rect: placed.rect,
                      // Each element is its own semantics node, so
                      // assistive technology reaches cues one by one instead
                      // of reading the plane as one merged label.
                      child: Semantics(
                        container: true,
                        child: MouseRegion(
                          onEnter: (_) => onPoint(placed.element.id),
                          onHover: (_) => onPoint(placed.element.id),
                          onExit: (_) => onPoint(null),
                          child: Rises(
                            child: _Comes(
                              shown: placed.shown,
                              child: placed.element.builder(
                                context,
                                TimelineElementBuildData(
                                  placed: placed,
                                  style: style,
                                  controller: controller,
                                  onCommitPreview: onCommitPreviews,
                                  resolveMovePreview: resolveMovePreview,
                                  moveAt: moveAt,
                                  snappingFor: snappingFor,
                                  resolveResize: resolveResize,
                                  neighbourOf: neighbourOf,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets [child] come in and leave as far as it is [shown].
class _Comes extends StatelessWidget {
  const _Comes({required this.shown, required this.child});

  final double shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: shown < 0.5,
    child: Opacity(
      opacity: shown,
      child: Transform.scale(scale: 0.94 + 0.06 * shown, child: child),
    ),
  );
}
