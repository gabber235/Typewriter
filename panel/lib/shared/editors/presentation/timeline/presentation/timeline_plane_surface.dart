import "package:typewriter_panel/typewriter_panel.dart";

/// Connects pointer navigation and visible element builders to [TimelinePlane].
///
/// Scroll and pinch gestures update the controller directly. The mouse draws a
/// box over the ground that selects what it touches, and moves the plane as
/// [MovesByHand] tells. A finger moves it on the ground. Element widgets
/// receive only the visible overscanned projection, while drag gestures are
/// handled by their specialised surfaces and cannot pan the plane at once.
class TimelinePlaneSurface extends HookWidget {
  const TimelinePlaneSurface({
    required this.controller,
    required this.style,
    required this.placement,
    required this.sizing,
    required this.onCommitPreviews,
    required this.resolveMovePreview,
    required this.moveAt,
    required this.snappingFor,
    required this.resolveResize,
    required this.neighbourOf,
    required this.onPoint,
    required this.onBoxed,
    super.key,
  });

  final TimelineController controller;
  final TimelineStyle style;
  final TimelinePlacementResult placement;
  final TimelineSizing sizing;
  final Future<void> Function() onCommitPreviews;
  final MoveTimelinePreview? Function(TimelineIdentifier id) resolveMovePreview;
  final TimelineMoveAt moveAt;
  final TimelineSnapping Function(TimelineIdentifier id) snappingFor;
  final TimelineResize? Function(TimelineEdge edge) resolveResize;
  final TimelineEdge? Function(TimelineEdge edge) neighbourOf;

  /// Tells which element the pointer moves on, or null when it leaves one.
  final ValueChanged<TimelineIdentifier?> onPoint;

  /// Receives what a box touches. Null where nothing can be selected.
  final ValueChanged<Iterable<TimelineIdentifier>>? onBoxed;

  @override
  Widget build(BuildContext context) {
    final viewport = sizing.viewport;
    final lastScale = useRef(1.0);
    final lastFocalPoint = useRef(Offset.zero);
    final lastPinch = useRef(1.0);
    final offset = Offset(viewport.horizontalOffset, viewport.verticalOffset);
    // One corner stays on the plane when that moves, the other with the mouse.
    final boxFrom = useState<Offset?>(null);
    final boxTo = useState(Offset.zero);
    final box = switch (boxFrom.value) {
      final from? => Rect.fromPoints(from - offset, boxTo.value),
      null => null,
    };
    final touched = box == null
        ? const <TimelinePlacedElement>[]
        : [
            for (final placed in placement.visibleElements)
              if (placed.rect.overlaps(box)) placed,
          ];
    final rows = <TimelineIdentifier, ArrivalRow>{};
    ArrivalRow rowOf(TimelinePlacedElement placed) =>
        rows[placed.element.id] ??= ArrivalRow.at(
          placed.trackId,
          left: placed.rect.left - offset.dx,
          width: placed.rect.width,
          length: viewport.planeWidth,
          owner: switch (placement.placementById[placed.element.parentId]) {
            final owner? => rowOf(owner),
            null => null,
          },
        );
    void move(Offset by) =>
        controller.panBy(dx: -by.dx, dy: -by.dy, animate: false);

    void zoomAtPointer(double localDx, double scaleDelta) {
      controller.zoomAt(
        localDx: localDx,
        scaleDelta: scaleDelta,
        minPixelsPerFrame: style.minPixelsPerFrame,
        maxPixelsPerFrame: style.maxPixelsPerFrame,
        animate: false,
      );
    }

    /// Makes all tracks taller or lower by scrolling [by] pixels.
    void sizeAtPointer(double localDy, double by) =>
        sizing.all(exp(-by * 0.0025), at: localDy, glides: false);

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
        if (HeldCommands.sizeWithWheel.isHeld) {
          return sizeAtPointer(localPosition.dy, scrollDelta.dy);
        }
        controller.panBy(
          dx: scrollDelta.dx,
          dy: scrollDelta.dy,
          animate: false,
        );
      }
    }

    final plane = Listener(
      onPointerSignal: handlePointerSignal,
      onPointerPanZoomStart: (_) => lastPinch.value = 1,
      onPointerPanZoomUpdate: (event) {
        if (HeldCommands.sizeWithWheel.isHeld) {
          return sizeAtPointer(event.localPosition.dy, -event.panDelta.dy);
        }
        move(event.panDelta);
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
          move(focalDelta);

          final scaleDelta = details.scale / lastScale.value;
          lastScale.value = details.scale;
          zoomAtPointer(details.localFocalPoint.dx, scaleDelta);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (details) {
            if (onBoxed == null || details.kind != PointerDeviceKind.mouse) {
              return;
            }
            boxFrom.value = details.localPosition + offset;
            boxTo.value = details.localPosition;
          },
          onPanUpdate: (details) {
            if (boxFrom.value != null) {
              boxTo.value = details.localPosition;
            } else if (!controller.inPreview) {
              move(details.delta);
            }
          },
          onPanEnd: (_) {
            if (boxFrom.value == null) return;
            boxFrom.value = null;
            onBoxed?.call([for (final placed in touched) placed.element.id]);
          },
          onPanCancel: () => boxFrom.value = null,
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
                        child: _InItsRow(
                          placed: placed,
                          row: rowOf(placed),
                          taken: controller.inUse.contains(placed.element.id),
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
    );
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          MovesByHand(onMove: move, child: plane),
          IgnorePointer(
            child: CustomPaint(
              painter: _TouchedPainter(
                [for (final placed in touched) placed.rect],
                context.colors.selection,
                context.shapes.mediumBorderRadius,
              ),
            ),
          ),
          SelectionBox(box: box),
        ],
      ),
    );
  }
}

/// Brings an element in along with its track as the page arrives: a block is
/// drawn from its start on, and a moment lands as that is reached.
class _InItsRow extends StatelessWidget {
  const _InItsRow({
    required this.placed,
    required this.row,
    required this.taken,
    required this.child,
  });

  final TimelinePlacedElement placed;
  final ArrivalRow row;
  final bool taken;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (placed.element) {
    TimelineKeyframe() => Lands(along: row, taken: taken, child: child),
    TimelineSegment() => Draws(
      row: row,
      radius: context.shapes.mediumBorderRadius,
      taken: taken,
      child: child,
    ),
  };
}

/// Rings what a box touches.
class _TouchedPainter extends CustomPainter {
  _TouchedPainter(this.touched, this.color, this.radius);

  final List<Rect> touched;
  final Color color;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    for (final rect in touched) {
      canvas.drawRRect(radius.toRRect(rect.inflate(2)), ring);
    }
  }

  @override
  bool shouldRepaint(_TouchedPainter old) =>
      color != old.color || !listEquals(touched, old.touched);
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
