import "package:typewriter_panel/typewriter_panel.dart";

/// Builds context sensitive navigation, zoom, and edit mode shortcuts.
///
/// Edit mode activation requires [canCommit] and a focused selectable element.
/// The returned actions start previews or change viewport state; committing is
/// keyboard mode completion uses [TimelineCommitIntent]. Pointer surfaces
/// finish previews directly, with both paths delegating to the timeline caller.
List<ActionShortcut> buildTimelineShortcuts({
  required bool canCommit,
  required Object currentInteractionMode,
  required TimelineController controller,
  required TimelineStyle style,
  required TimelineViewport viewport,
  required TimelineLayoutResult layout,
  required TimelinePlacementResult placement,
  required GlobalKey planeGlobalKey,
  required List<MoveTimelinePreview> Function(TimelineIdentifier id)
  resolveMovePreviews,
  required List<TimelinePreview> Function(
    TimelineIdentifier id,
    TimelineInteractionMode mode,
  )
  resolveResizePreviews,
  required ValueNotifier<double> totalDelta,
}) {
  // Edits start from normal mode only, so starting one never drops another
  // that was not saved yet.
  final canStartEdit = canCommit && currentInteractionMode is NormalMode;
  void startResize(WidgetRef ref, TimelineInteractionMode edge) =>
      _startResizeMode(
        ref: ref,
        edge: edge,
        controller: controller,
        placement: placement,
        viewport: viewport,
        resolveResizePreviews: resolveResizePreviews,
        totalDelta: totalDelta,
      );

  return [
    if (canStartEdit)
      ActionShortcut(
        command: BoardCommands.move,
        icon: const Icones(Ion.md_move),
        onInvoke: (ref) => _invokeTimelineMoveModeActivate(
          ref: ref,
          controller: controller,
          placement: placement,
          viewport: viewport,
          resolveMovePreviews: resolveMovePreviews,
          totalDelta: totalDelta,
        ),
        priority: 10,
      ),
    if (canStartEdit)
      ActionShortcut(
        command: BoardCommands.resize,
        icon: const Icones(Lucide.move_diagonal_2),
        onInvoke: (ref) => startResize(ref, TimelineInteractionMode.resizeEnd),
        priority: 10,
      ),
    if (canStartEdit)
      ActionShortcut(
        command: BoardCommands.resizeFromStart,
        icon: const Icones(Lucide.move_diagonal_2),
        onInvoke: (ref) =>
            startResize(ref, TimelineInteractionMode.resizeStart),
        priority: 10,
      ),
    ActionShortcut(
      command: BoardCommands.zoomIn,
      priority: -2,
      onInvoke: (_) => _invokeTimelineZoomIn(
        planeGlobalKey: planeGlobalKey,
        controller: controller,
        style: style,
      ),
    ),
    ActionShortcut(
      command: BoardCommands.zoomOut,
      priority: -2,
      onInvoke: (_) => _invokeTimelineZoomOut(
        planeGlobalKey: planeGlobalKey,
        controller: controller,
        style: style,
      ),
    ),
    ActionShortcut(
      command: BoardCommands.zoomReset,
      priority: -2,
      onInvoke: (_) => _invokeTimelineZoomReset(
        controller: controller,
        style: style,
        viewport: viewport,
        layout: layout,
      ),
    ),
    if (currentInteractionMode is NormalMode)
      ActionShortcut.direction(
        command: BoardCommands.slideTimeline,
        priority: 1,
        onDirection: (_, direction) =>
            _invokeTimelinePlaneMove(direction, controller),
      ),
  ];
}

/// Converts the editor's primary focused selectable into a timeline ID.
TimelineIdentifier? _focusedTimelineId() {
  final primaryFocusedId = SelectableScope.primaryFocusedId();
  if (primaryFocusedId == null) return null;
  return TimelineIdentifier(primaryFocusedId.id);
}

Object? _invokeTimelineMoveModeActivate({
  required WidgetRef ref,
  required TimelineController controller,
  required TimelinePlacementResult placement,
  required TimelineViewport viewport,
  required List<MoveTimelinePreview> Function(TimelineIdentifier id)
  resolveMovePreviews,
  required ValueNotifier<double> totalDelta,
}) {
  final identifier = _focusedTimelineId();
  if (identifier == null) return null;

  ref.read(currentInteractionModeProvider.notifier).setMode(TimelineMoveMode());
  controller.startInteractionSession(previews: resolveMovePreviews(identifier));
  totalDelta.value = 0;

  final element = placement.placementById[identifier];
  if (element != null) {
    controller.centerOn(viewport, element);
  }
  return null;
}

void _startResizeMode({
  required WidgetRef ref,
  required TimelineInteractionMode edge,
  required TimelineController controller,
  required TimelinePlacementResult placement,
  required TimelineViewport viewport,
  required List<TimelinePreview> Function(
    TimelineIdentifier id,
    TimelineInteractionMode mode,
  )
  resolveResizePreviews,
  required ValueNotifier<double> totalDelta,
}) {
  final identifier = _focusedTimelineId();
  if (identifier == null) return;

  ref
      .read(currentInteractionModeProvider.notifier)
      .setMode(TimelineResizeMode(mode: edge));
  controller.startInteractionSession(
    previews: resolveResizePreviews(identifier, edge),
  );
  totalDelta.value = 0;

  final element = placement.placementById[identifier];
  if (element != null) {
    controller.centerOn(viewport, element);
  }
}

Object? _invokeTimelineZoomIn({
  required GlobalKey planeGlobalKey,
  required TimelineController controller,
  required TimelineStyle style,
}) {
  final planeBox =
      planeGlobalKey.currentContext?.findRenderObject() as RenderBox?;
  if (planeBox == null) return null;
  final focal = planeBox.size.center(Offset.zero);
  final scaleDelta = exp(25 * 0.0025);
  controller.zoomAt(
    localDx: focal.dx,
    scaleDelta: scaleDelta,
    minPixelsPerFrame: style.minPixelsPerFrame,
    maxPixelsPerFrame: style.maxPixelsPerFrame,
  );
  return null;
}

Object? _invokeTimelineZoomOut({
  required GlobalKey planeGlobalKey,
  required TimelineController controller,
  required TimelineStyle style,
}) {
  final planeBox =
      planeGlobalKey.currentContext?.findRenderObject() as RenderBox?;
  if (planeBox == null) return null;
  final focal = planeBox.size.center(Offset.zero);
  final scaleDelta = exp(-25 * 0.0025);
  controller.zoomAt(
    localDx: focal.dx,
    scaleDelta: scaleDelta,
    minPixelsPerFrame: style.minPixelsPerFrame,
    maxPixelsPerFrame: style.maxPixelsPerFrame,
  );
  return null;
}

void _invokeTimelineZoomReset({
  required TimelineController controller,
  required TimelineStyle style,
  required TimelineViewport viewport,
  required TimelineLayoutResult layout,
}) {
  controller.resetZoom(
    viewport,
    layout,
    minPixelsPerFrame: style.minPixelsPerFrame,
    maxPixelsPerFrame: style.maxPixelsPerFrame,
  );
}

void _invokeTimelinePlaneMove(
  TraversalDirection direction,
  TimelineController controller,
) {
  final (dx, dy) = switch (direction) {
    TraversalDirection.up => (0, -1),
    TraversalDirection.down => (0, 1),
    TraversalDirection.left => (-1, 0),
    TraversalDirection.right => (1, 0),
  };

  final frames = HeldCommands.biggerSteps.isHeld ? 100 : 10;
  final factor = controller.pixelsPerFrame * frames;

  final fullDx = dx * factor;
  final fullDy = dy * factor;

  controller.panBy(dx: fullDx, dy: fullDy);
}
