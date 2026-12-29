import "package:typewriter_panel/typewriter_panel.dart";

/// The frame values a timeline caller must apply to one source element.
///
/// This is an outcome, not a persistence command. The callback receives all
/// previews in the session after the controller clears them. A caller that
/// cannot save the values must surface recovery through its own editor state.
class TimelineCommitPayload {
  const TimelineCommitPayload({
    required this.id,
    required this.startFrame,
    required this.endFrame,
  });

  final TimelineIdentifier id;
  final int startFrame;
  final int endFrame;
}

/// Persists committed frame changes outside the timeline feature.
typedef TimelineCommit = Future<void> Function(
  List<TimelineCommitPayload> changes,
);

/// Interactive frame editor for tracks, segments, and keyframes.
///
/// The widget derives layout and placement from [data], owns transient focus,
/// pan, zoom, and preview lifecycle, and delegates source mutation to
/// [onElementsCommited]. A missing callback disables keyboard edit modes and
/// drops pointer previews at gesture completion.
class Timeline extends HookConsumerWidget {
  const Timeline({
    required this.data,
    this.style,
    this.onElementsCommited,
    super.key,
  });

  final TimelineData data;
  final TimelineStyle? style;
  final TimelineCommit? onElementsCommited;

  int framesJump() => HeldCommands.biggerSteps.isHeld ? 10 : 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickerProvider = useSingleTickerProvider();
    final normalHeaderWidth = context.responsive<double>(
      mobile: 100,
      desktop: 200,
    );
    final controller = useTimelineController(
      tickerProvider: tickerProvider,
      headerWidth: normalHeaderWidth,
    );
    final planeGlobalKey = useGlobalKey();

    // A plane of its own on the page: what goes on beyond it ends at its edge.
    return ClipRRect(
      borderRadius: context.shapes.mediumBorderRadius,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return HookBuilder(
            builder: (context) {
              final style = useMemoized(
                () => this.style ?? TimelineStyle.fallback(Theme.of(context)),
                [this.style, Theme.of(context)],
              );
              final headerWidth = useMemoized(
                () => controller.headerWidth
                    .clamp(
                      style.minHeaderWidth,
                      min(style.maxHeaderWidth, constraints.maxWidth * 0.55),
                    )
                    .toDouble(),
                [controller.headerWidth, style, constraints.maxWidth],
              );
              const handleWidth = 16.0;
              final bodyHeight = useMemoized(
                () => max(0.0, constraints.maxHeight - style.rulerHeight),
                [constraints.maxHeight, style.rulerHeight],
              );
              final planeWidth = useMemoized(
                () =>
                    max(0.0, constraints.maxWidth - headerWidth - handleWidth),
                [constraints.maxWidth, headerWidth],
              );
              final viewport = useMemoized(
                () => TimelineViewport(
                  headerWidth: headerWidth,
                  planeWidth: planeWidth,
                  planeHeight: bodyHeight,
                  horizontalOffset: controller.horizontalOffset,
                  verticalOffset: controller.verticalOffset,
                  pixelsPerFrame: controller.pixelsPerFrame,
                ),
                [
                  headerWidth,
                  planeWidth,
                  bodyHeight,
                  controller.horizontalOffset,
                  controller.verticalOffset,
                  controller.pixelsPerFrame,
                ],
              );

              final layout = useMemoized(
                () => TimelineLayoutEngine().build(
                  data: data,
                  previews: controller.previews,
                ),
                [data, controller.previews],
              );
              final didApplyInitialZoom = useRef(false);
              final left = useMemoized(() => TimelineLook.leftAt(context));
              useEffect(() {
                void remember() {
                  if (didApplyInitialZoom.value) {
                    TimelineLook.of(controller).leave(context);
                  }
                }

                controller.addListener(remember);
                return () => controller.removeListener(remember);
              }, [controller]);
              final canApplyInitialZoom =
                  viewport.planeWidth.isFinite &&
                  viewport.planeWidth > 0 &&
                  layout.placementsById.isNotEmpty;
              final placement = useMemoized(
                () => TimelinePlacementEngine().build(
                  layout: layout,
                  viewport: viewport,
                  style: style,
                ),
                [layout, viewport, style],
              );

              useDelayedExecution(() {
                if (didApplyInitialZoom.value || !canApplyInitialZoom) {
                  return null;
                }
                if (left != null) {
                  controller.show(left);
                  didApplyInitialZoom.value = true;
                  return null;
                }

                didApplyInitialZoom.value = controller.resetZoom(
                  viewport,
                  layout,
                  minPixelsPerFrame: style.minPixelsPerFrame,
                  maxPixelsPerFrame: style.maxPixelsPerFrame,
                  animate: false,
                );
                return null;
              }, [canApplyInitialZoom]);

              List<MoveTimelinePreview> resolveMovePreviews(
                TimelineIdentifier id,
              ) => [?data.movePreview(id)];

              TimelinePreview? buildResizePreview(
                TimelineSegment segment,
                TimelineInteractionMode mode,
              ) {
                switch (mode) {
                  case TimelineInteractionMode.resizeStart:
                    return data.resizeStartPreview(segment.id);
                  case TimelineInteractionMode.resizeEnd:
                    return data.resizeEndPreview(segment.id);
                  case TimelineInteractionMode.move:
                    throw ArgumentError.value(
                      mode,
                      "mode",
                      "Invalid mode for segment resize",
                    );
                }
              }

              TimelinePreview? findAdjacentPreview(
                TimelineIdentifier id,
                TimelineInteractionMode mode,
              ) {
                final source = data.elementsById[id];
                if (source is! TimelineSegment) return null;

                final targetFrame = switch (mode) {
                  TimelineInteractionMode.resizeStart => source.startFrame - 1,
                  TimelineInteractionMode.resizeEnd => source.endFrame + 1,
                  TimelineInteractionMode.move => null,
                };
                if (targetFrame == null) return null;

                final parentId = source.parentId;
                final parentElement = parentId == null
                    ? null
                    : data.elementsById[parentId];
                List<TimelineTrackBlockPlacement> siblings;

                final placement = layout.placementsById[source.id]!;

                if (parentElement is TimelineSegment) {
                  siblings = parentElement.children
                      .where((element) => element.id != source.id)
                      .map((element) => layout.placementsById[element.id])
                      .nonNulls
                      .toList();
                } else {
                  final sourceTrackId = data.trackByElementId[id];
                  if (sourceTrackId == null) return null;
                  siblings = data.tracks
                      .firstWhere((track) => track.id == sourceTrackId)
                      .elements
                      .where((element) => element.id != source.id)
                      .map((element) => layout.placementsById[element.id])
                      .nonNulls
                      .toList();
                }

                TimelineSegment? adjacent;
                for (final sibling in siblings) {
                  if (sibling.lane != placement.lane) continue;
                  final siblingElement = sibling.element;
                  if (siblingElement is! TimelineSegment) continue;

                  final isMatch = switch (mode) {
                    TimelineInteractionMode.resizeStart =>
                      siblingElement.endFrame == targetFrame,
                    TimelineInteractionMode.resizeEnd =>
                      siblingElement.startFrame == targetFrame,
                    TimelineInteractionMode.move => false,
                  };
                  if (!isMatch) continue;

                  adjacent = siblingElement;
                  break;
                }

                if (adjacent == null) return null;

                final adjacentMode = switch (mode) {
                  TimelineInteractionMode.resizeStart =>
                    TimelineInteractionMode.resizeEnd,
                  TimelineInteractionMode.resizeEnd =>
                    TimelineInteractionMode.resizeStart,
                  TimelineInteractionMode.move => throw StateError(
                    "Invalid mode, should not be possible",
                  ),
                };

                return buildResizePreview(adjacent, adjacentMode);
              }

              List<TimelinePreview> resolveResizePreviews(
                TimelineIdentifier id,
                TimelineInteractionMode mode,
              ) {
                final segment = data.elementsById[id];
                if (segment is! TimelineSegment) return [];
                final preview = buildResizePreview(segment, mode);
                if (preview == null) return [];
                return [preview, ?findAdjacentPreview(preview.id, mode)];
              }

              Future<void> commitPreviews(
                List<TimelinePreview> previews,
              ) async {
                if (previews.isEmpty) return;

                if (onElementsCommited == null) return;

                await onElementsCommited!([
                  for (final preview in previews)
                    TimelineCommitPayload(
                      id: preview.id,
                      startFrame: preview.startFrame,
                      endFrame: preview.endFrame,
                    ),
                ]);
              }

              final pointed = useState<TimelineIdentifier?>(null);
              // What is held counts, also when the pointer runs ahead of it.
              final spanning =
                  placement.visibleElements.firstWhereOrNull(
                    (placed) => placed.isPrimaryPreview,
                  ) ??
                  placement.placementById[pointed.value];

              final plane = TimelinePlaneSurface(
                controller: controller,
                style: style,
                viewport: viewport,
                placement: placement,
                onCommitPreviews: commitPreviews,
                resolveMovePreviews: resolveMovePreviews,
                resolveResizePreviews: resolveResizePreviews,
                onPoint: (id) => pointed.value = id,
                key: planeGlobalKey,
              );

              final currentInteractionMode = ref.watch(
                currentInteractionModeProvider,
              );

              final ignoreCentering = useState<List<SelectableIdentifier>>([]);
              final totalDelta = useState(0.0);

              useEffect(() {
                void onFocusChange() {
                  final focused = SelectableScope.primaryFocusedId();
                  if (focused == null) return;
                  if (ignoreCentering.value.remove(focused)) return;
                  final identifier = TimelineIdentifier(focused.id);
                  final element = placement.placementById[identifier];
                  if (element == null) return;

                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    controller.centerOn(viewport, element);
                  });
                }

                FocusManager.instance.addListener(onFocusChange);
                return () {
                  FocusManager.instance.removeListener(onFocusChange);
                };
              }, [placement]);

              return ManagedActionSet(
                shortcuts: buildTimelineShortcuts(
                  canCommit: onElementsCommited != null,
                  currentInteractionMode: currentInteractionMode,
                  controller: controller,
                  style: style,
                  viewport: viewport,
                  layout: layout,
                  placement: placement,
                  planeGlobalKey: planeGlobalKey,
                  resolveMovePreviews: resolveMovePreviews,
                  resolveResizePreviews: resolveResizePreviews,
                  totalDelta: totalDelta,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: headerWidth,
                      child: Column(
                        children: [
                          TimelineTopLeftHeader(
                            viewport: viewport,
                            style: style,
                          ),
                          Expanded(
                            child: TimelineTrackHeaders(
                              placement: placement,
                              viewport: viewport,
                              style: style,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: handleWidth,
                      color: style.palette.headerBackground,
                      child: DragHandle(
                        semanticLabel: "Timeline header width",
                        axis: Axis.horizontal,
                        normalSize: normalHeaderWidth,
                        getSize: () => controller.headerWidth,
                        onSizeChange: controller.setHeaderWidth,
                        minSize: style.minHeaderWidth,
                        maxSize: min(
                          style.maxHeaderWidth,
                          constraints.maxWidth * 0.55,
                        ),
                        hitThickness: handleWidth,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TimelineRuler(
                            viewport: viewport,
                            style: style,
                            span: spanning?.framesAt(viewport.pixelsPerFrame),
                          ),
                          Expanded(
                            child: Actions(
                              actions: {
                                SelectedSelectorIntent:
                                    CallbackAction<SelectedSelectorIntent>(
                                      onInvoke: (intent) {
                                        // Tap selection already places the element under the pointer. Centering
                                        // it again would move the plane away from the user's click target.
                                        if (!intent.throughTap) return null;
                                        ignoreCentering.value = [
                                          ...ignoreCentering.value,
                                          intent.selectableId,
                                        ];
                                        return null;
                                      },
                                    ),

                                TimelineMoveIntent:
                                    CallbackAction<TimelineMoveIntent>(
                                      onInvoke: (intent) {
                                        assert(
                                          onElementsCommited != null,
                                          "onElementsCommited must be provided",
                                        );
                                        final direction = intent.direction;
                                        final moveDelta = switch (direction) {
                                          TraversalDirection.left => -1,
                                          TraversalDirection.right => 1,
                                          _ => 0,
                                        };

                                        final movePixels =
                                            moveDelta *
                                            controller.pixelsPerFrame *
                                            framesJump();
                                        totalDelta.value += movePixels;
                                        controller.updateInteraction(
                                          totalDelta.value,
                                        );

                                        final primaryFocusedId =
                                            SelectableScope.primaryFocusedId();
                                        if (primaryFocusedId == null) return;
                                        final identifier = TimelineIdentifier(
                                          primaryFocusedId.id,
                                        );
                                        final element =
                                            placement.placementById[identifier];
                                        if (element != null) {
                                          controller.centerOn(
                                            viewport,
                                            element,
                                          );
                                        }
                                        return null;
                                      },
                                    ),
                                TimelineResizeIntent:
                                    CallbackAction<TimelineResizeIntent>(
                                      onInvoke: (intent) {
                                        assert(
                                          onElementsCommited != null,
                                          "onElementsCommited must be provided",
                                        );

                                        final direction = intent.direction;
                                        final moveDelta = switch (direction) {
                                          TraversalDirection.left => -1,
                                          TraversalDirection.right => 1,
                                          _ => 0,
                                        };

                                        final movePixels =
                                            moveDelta *
                                            controller.pixelsPerFrame *
                                            framesJump();
                                        totalDelta.value += movePixels;
                                        controller.updateInteraction(
                                          totalDelta.value,
                                        );

                                        final primaryFocusedId =
                                            SelectableScope.primaryFocusedId();
                                        if (primaryFocusedId == null) return;
                                        final identifier = TimelineIdentifier(
                                          primaryFocusedId.id,
                                        );
                                        final element =
                                            placement.placementById[identifier];
                                        if (element != null) {
                                          controller.centerOn(
                                            viewport,
                                            element,
                                          );
                                        }
                                        return null;
                                      },
                                    ),

                                TimelineCommitIntent:
                                    CallbackAction<TimelineCommitIntent>(
                                      onInvoke: (intent) {
                                        final previews = controller
                                            .finishInteractionSession();
                                        commitPreviews(previews);
                                        return null;
                                      },
                                    ),
                              },
                              child: plane,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
