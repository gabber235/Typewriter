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
    this.owner,
  });

  final TimelineIdentifier id;
  final int startFrame;
  final int endFrame;

  /// The segment or track it goes to, or null when it stays with its owner.
  final TimelineIdentifier? owner;
}

/// Persists committed frame changes outside the timeline feature.
typedef TimelineCommit = Future<void> Function(
  List<TimelineCommitPayload> changes,
);

/// How long the pointer rests on an element before the ruler marks it.
const _rest = Duration(milliseconds: 260);

/// The room below the last track, for the button that floats over the page.
const _roomBelow = 96.0;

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
    this.canOwn,
    this.onBoxed,
    this.selected,
    super.key,
  });

  final TimelineData data;
  final TimelineStyle? style;
  final TimelineCommit? onElementsCommited;

  /// Whether the first can own the second, a segment or track and an element.
  /// Without it everything stays with its owner.
  final bool Function(TimelineIdentifier owner, TimelineIdentifier element)?
  canOwn;

  /// What takes the element [id] to [owner], or null when it cannot go there.
  MoveTimelinePreview? _moveTo(
    TimelineIdentifier owner,
    TimelineIdentifier id,
  ) {
    final element = data.elementsById[id];
    if (element == null || data.isIn(owner, id)) return null;
    if (owner == (element.parentId ?? data.trackByElementId[id])) {
      return data.movePreview(id);
    }
    return canOwn?.call(owner, id) ?? false
        ? data.movePreview(id, into: owner)
        : null;
  }

  /// Receives what a box touches. Without it, the mouse draws none.
  final ValueChanged<Iterable<TimelineIdentifier>>? onBoxed;

  /// What is selected, by the id of its element or track. What gets selected
  /// while it is out of sight comes to the middle.
  final ValueListenable<List<SelectableIdentifier>>? selected;

  /// Where [id] is on the whole timeline once all is at rest, also when it is
  /// not built. A track is wherever the view is from left to right.
  Rect? _placeOf(
    TimelineIdentifier id,
    TimelineController controller,
    TimelineLayoutResult layout,
    TimelineViewport viewport,
    TimelineStyle style,
    TimelineSizeOf sizeOf,
  ) {
    const engine = TimelinePlacementEngine();
    TimelinePlacementResult from(double width, double height) => engine.build(
      layout: layout,
      viewport: TimelineViewport(
        headerWidth: viewport.headerWidth,
        planeWidth: width,
        planeHeight: height,
        horizontalOffset: 0,
        verticalOffset: 0,
        pixelsPerFrame: viewport.pixelsPerFrame,
      ),
      style: style,
      sizeOf: sizeOf,
    );
    final size = from(0, 0);
    final all = from(size.contentWidth, size.contentHeight);
    final track = all.tracks.firstWhereOrNull((it) => it.track.id == id);
    return track == null
        ? all.placementById[id]?.rect
        : Rect.fromLTWH(
            controller.horizontalOffset,
            track.top,
            viewport.planeWidth,
            track.height,
          );
  }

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
                  previews: controller.shownPreviews,
                ),
                [data, controller.shownPreviews],
              );
              final moves = !MediaQuery.disableAnimationsOf(context);
              final sizing = TimelineSizing(
                controller: controller,
                layout: layout,
                lanes: style.lanes.forText(MediaQuery.textScalerOf(context)),
                viewport: viewport,
                moves: moves,
              );
              final sizeOf = sizing.now;
              final motion = controller.motion
                ..follow(layout, sizeOf: sizeOf, animate: moves)
                ..guide(controller.guides, animate: moves);
              final didApplyInitialZoom = useRef(false);
              final left = useMemoized(() => TimelineLook.leftAt(context));
              Set<TimelineIdentifier> selected() => {
                for (final id in this.selected?.value ?? const [])
                  TimelineIdentifier(id.id),
              };
              useEffect(() {
                void remember() {
                  if (didApplyInitialZoom.value) {
                    TimelineLook.of(
                      controller,
                      selected: selected(),
                    ).leave(context);
                  }
                }

                controller.addListener(remember);
                return () => controller.removeListener(remember);
              }, [controller]);
              controller.inUse = {
                ...selected(),
                if (SelectableScope.primaryFocusedId() case final focused?)
                  TimelineIdentifier(focused.id),
              };
              final canApplyInitialZoom =
                  viewport.planeWidth.isFinite &&
                  viewport.planeWidth > 0 &&
                  layout.placementsById.isNotEmpty;
              final placement = TimelinePlacementEngine().build(
                layout: layout,
                viewport: viewport,
                style: style,
                sizeOf: sizeOf,
                motion: motion,
              );
              final shownNow = useRef(placement)..value = placement;
              controller.setExtent(
                horizontal: placement.contentWidth - planeWidth,
                vertical: placement.contentHeight + _roomBelow - bodyHeight,
              );

              final known = useRef(left?.selected ?? const {});

              /// Shows what gets selected from elsewhere, such as by a search.
              void showSelected({bool animate = true}) {
                final chosen = selected();
                final wasThere = chosen.any(known.value.contains);
                known.value = const {};
                if (chosen.length != 1 || wasThere) return;
                final place = _placeOf(
                  chosen.single,
                  controller,
                  layout,
                  viewport,
                  style,
                  sizing.wanted,
                );
                if (place == null) return;
                controller.bringToMiddle(viewport, place, animate: animate);
              }

              final latestShow = useRef(showSelected)..value = showSelected;
              useEffect(() {
                void show() => latestShow.value();
                this.selected?.addListener(show);
                return () => this.selected?.removeListener(show);
              }, [this.selected]);

              useDelayedExecution(() {
                if (didApplyInitialZoom.value || !canApplyInitialZoom) {
                  return null;
                }
                // The next build knows how far it can scroll.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) latestShow.value(animate: false);
                });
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

              final arriving = data.tracks
                  .firstWhereOrNull((track) => track.arrives)
                  ?.id;
              useEffect(() {
                if (arriving == null) return null;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final stack = TimelineStack(layout, sizing.wanted);
                  final top = stack.topOf(arriving);
                  if (context.mounted && top != null) {
                    controller.revealRow(
                      viewport,
                      top,
                      top + stack.heightOf(arriving)!,
                    );
                  }
                });
                return null;
              }, [arriving]);

              Future<void> commitPreviews() async {
                final previews = controller.finishInteractionSession();
                try {
                  if (previews.isEmpty) return;
                  await onElementsCommited?.call([
                    for (final preview in previews) ...data.changesOf(preview),
                  ]);
                } finally {
                  if (context.mounted) controller.landed();
                }
              }

              final pointed = useState<TimelineIdentifier?>(null);
              final resting = useRef<Timer?>(null);
              useEffect(
                () =>
                    () => resting.value?.cancel(),
                const [],
              );
              void point(TimelineIdentifier? id) {
                if (id != null && id == pointed.value) return;
                resting.value?.cancel();
                pointed.value = null;
                if (id == null) return;
                resting.value = Timer(_rest, () => pointed.value = id);
              }

              // What is held counts, also when the pointer runs ahead of it.
              final spanning =
                  placement.visibleElements.firstWhereOrNull(
                    (placed) => placed.isPrimaryPreview,
                  ) ??
                  placement.placementById[pointed.value];
              motion.point(spanning, animate: moves);
              controller.keepMoving();

              final plane = TimelinePlaneSurface(
                controller: controller,
                style: style,
                placement: placement,
                sizing: sizing,
                onCommitPreviews: commitPreviews,
                resolveMovePreview: data.movePreview,
                moveAt: (id, position) => shownNow.value
                    .ownersAt(
                      position +
                          Offset(
                            controller.horizontalOffset,
                            controller.verticalOffset,
                          ),
                    )
                    .map((owner) => _moveTo(owner, id))
                    .nonNulls
                    .firstOrNull,
                snappingFor: (id) => TimelineSnapping(data, held: {id}),
                resolveResize: (edge) => data.resizeOf(edge, layout),
                neighbourOf: (edge) => data.neighbourOf(edge, layout),
                onPoint: point,
                onBoxed: onBoxed,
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
                    controller.reveal(viewport, element);
                  });
                }

                FocusManager.instance.addListener(onFocusChange);
                return () {
                  FocusManager.instance.removeListener(onFocusChange);
                };
              }, [placement]);

              /// Takes what is moved to the owner above or below its own.
              void change(TraversalDirection direction) {
                final held = controller.previews.firstOrNull;
                if (held is! MoveTimelinePreview) return;
                final moves = [
                  for (final owner in data.ownersAround(held))
                    ?_moveTo(owner, held.id),
                ];
                final now = moves.indexWhere((it) => it.into == held.into);
                final next =
                    now + (direction == TraversalDirection.down ? 1 : -1);
                if (now < 0 || next < 0 || next >= moves.length) return;
                controller.moveInto(moves[next]);
              }

              /// Moves what is edited by one key press.
              void step(TraversalDirection direction, {bool both = false}) {
                final by = switch (direction) {
                  TraversalDirection.left => -1,
                  TraversalDirection.right => 1,
                  _ => 0,
                };
                totalDelta.value +=
                    by * controller.pixelsPerFrame * framesJump();
                controller.updateInteraction(totalDelta.value, together: both);
                final focused = SelectableScope.primaryFocusedId();
                if (focused == null) return;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final element = shownNow
                      .value
                      .placementById[TimelineIdentifier(focused.id)];
                  if (element != null && context.mounted) {
                    controller.reveal(viewport, element);
                  }
                });
              }

              return ManagedActionSet(
                shortcuts: buildTimelineShortcuts(
                  canCommit: onElementsCommited != null,
                  currentInteractionMode: currentInteractionMode,
                  controller: controller,
                  style: style,
                  sizing: sizing,
                  focusedTrack: () =>
                      switch (SelectableScope.primaryFocusedId()) {
                        final focused? => data.trackOf(
                          TimelineIdentifier(focused.id),
                        ),
                        null => null,
                      },
                  placement: placement,
                  planeGlobalKey: planeGlobalKey,
                  resolveMovePreview: data.movePreview,
                  resolveResize: (edge) => data.resizeOf(edge, layout),
                  totalDelta: totalDelta,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: headerWidth,
                      child: Column(
                        children: [
                          TimelineTopLeftHeader(
                            width: headerWidth,
                            sizing: sizing,
                            style: style,
                          ),
                          Expanded(
                            child: TimelineTrackHeaders(
                              placement: placement,
                              sizing: sizing,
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
                      child: Stack(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TimelineRuler(
                                viewport: viewport,
                                style: style,
                                span: motion.span,
                                guides: motion.guides,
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
                                            if (intent.direction
                                                case TraversalDirection.up ||
                                                    TraversalDirection.down) {
                                              change(intent.direction);
                                            }
                                            step(intent.direction);
                                            return null;
                                          },
                                        ),
                                    TimelineResizeIntent:
                                        CallbackAction<TimelineResizeIntent>(
                                          onInvoke: (intent) => step(
                                            intent.direction,
                                            both: intent.both,
                                          ),
                                        ),
                                    TimelineCommitIntent:
                                        CallbackAction<TimelineCommitIntent>(
                                          onInvoke: (_) => commitPreviews(),
                                        ),
                                  },
                                  child: plane,
                                ),
                              ),
                            ],
                          ),
                          if (TimelinePlays.of(context) case final playhead?)
                            Positioned.fill(
                              child: ClipRect(
                                child: TimelinePlayheadLight(
                                  playhead: playhead,
                                  viewport: viewport,
                                  placement: placement,
                                  rulerHeight: style.rulerHeight,
                                ),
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

extension on TimelineData {
  /// What a caller has to save for [preview], with what moves along inside it.
  Iterable<TimelineCommitPayload> changesOf(TimelinePreview preview) => [
    TimelineCommitPayload(
      id: preview.id,
      startFrame: preview.startFrame,
      endFrame: preview.endFrame,
      owner: preview.into,
    ),
    if (elementsById[preview.id] case final TimelineSegment segment)
      if (preview is ResizeStartTimelinePreview && preview.change != 0)
        for (final held in segment.heldUnder(preview))
          TimelineCommitPayload(
            id: held.id,
            startFrame: held.startFrame,
            endFrame: held.endFrame,
          ),
  ];
}
