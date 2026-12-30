import "package:typewriter_panel/typewriter_panel.dart";

/// Edits an element for as long as a person drags [child].
///
/// What is held is pulled to what is near, and [HeldCommands.withoutSnapping]
/// lets it go free. With [both], or while [HeldCommands.bothEdges] is held, the
/// segment that the edge touches goes along. Both can change halfway a drag.
/// The timeline scrolls along while the pointer is at its side. When this goes
/// away halfway a drag, such as when somebody deletes the element, the drag is
/// cancelled.
class TimelineDrag extends HookConsumerWidget {
  const TimelineDrag({
    required this.data,
    required this.mode,
    required this.start,
    required this.child,
    this.cursor = SystemMouseCursors.grab,
    this.both = false,
    this.betweenOwners = false,
    this.onTogether,
    super.key,
  });

  final TimelineElementBuildData data;
  final InteractionMode mode;

  /// What the drag edits, or null when there is nothing to edit.
  final TimelineResize? Function() start;
  final Widget child;
  final MouseCursor cursor;
  final bool both;

  /// Whether dragging it up or down takes it to another owner.
  final bool betweenOwners;

  /// Tells whether what the edge touches goes along.
  final ValueChanged<bool>? onTogether;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickers = useSingleTickerProvider();
    final controller = data.controller;
    final style = data.style;
    final held = useRef<_Held?>(null);

    void update() {
      final drag = held.value;
      if (drag == null) return;
      final delta =
          drag.moved + controller.horizontalOffset - drag.scrolledFrom;
      if (betweenOwners && drag.lifted) {
        final plane = context
            .findAncestorRenderObjectOfType<RenderTimelinePlane>();
        final id = data.element.id;
        final move = plane == null
            ? null
            : data.moveAt(id, plane.globalToLocal(drag.at));
        if (move != null) controller.moveInto(move);
      }
      final together = both || HeldCommands.bothEdges.isHeld;
      onTogether?.call(together);
      controller.updateInteraction(
        delta,
        together: together,
        rulerStep: HeldCommands.withoutSnapping.isHeld
            ? null
            : style.tickStep(
                controller.pixelsPerFrame,
                style.gridMajorMinSpacing,
              ),
      );
    }

    final latest = useRef(update)..value = update;
    // A modifier counts at once, not only when the pointer moves again.
    useHeldChange(update);

    final scrolling = useMemoized(() {
      var last = Duration.zero;
      return tickers.createTicker((elapsed) {
        // A ticker starts to count from nothing each time.
        final passed = elapsed < last ? elapsed : elapsed - last;
        last = elapsed;
        final speed = held.value?.scrolls ?? 0;
        if (speed == 0) return;
        controller.panBy(
          dx: speed * passed.inMicroseconds / Duration.microsecondsPerSecond,
          animate: false,
        );
        latest.value();
      });
    });
    useEffect(() => scrolling.dispose, const []);
    useEffect(
      () => () {
        final drag = held.value;
        held.value = null;
        if (drag == null) return;
        // Nothing can be told to build again while this goes away.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          controller.cancelInteraction();
          drag.leaveMode();
        });
      },
      const [],
    );

    void end(VoidCallback finish) {
      final drag = held.value;
      if (drag == null) return;
      held.value = null;
      scrolling.stop();
      finish();
      drag.leaveMode();
    }

    void begin(DragStartDetails details) {
      final edit = start();
      if (edit == null) return;
      held.value = _Held(
        controller.horizontalOffset,
        details.globalPosition,
        panel: Overlay.of(context, rootOverlay: true).context,
      );
      unawaited(scrolling.start());
      controller.startInteractionSession(
        previews: [edit.own],
        neighbour: edit.neighbour,
        snapping: data.snappingFor(edit.own.id),
      );
      ref.read(currentInteractionModeProvider.notifier).setMode(mode);
    }

    void go(DragUpdateDetails details) {
      final drag = held.value;
      if (drag == null) return;
      final plane = context
          .findAncestorRenderObjectOfType<RenderTimelinePlane>();
      drag
        ..moved += details.delta.dx
        ..to(details.globalPosition)
        ..scrolls = 0;
      if (plane != null) {
        final speed = _scrollAt(
          plane.globalToLocal(details.globalPosition).dx,
          plane.size.width,
        );
        // What is grabbed at a side can still be dragged away from it.
        if (speed.sign == drag.moved.sign) drag.scrolls = speed;
      }
      update();
    }

    void cancel() => end(controller.cancelInteraction);
    void drop(DragEndDetails _) => end(data.onCommitPreview);

    final dragged = GestureDetector(
      behavior: HitTestBehavior.opaque,
      // A finger that goes up or down first scrolls the rows.
      supportedDevices: betweenOwners ? _fingers : null,
      onHorizontalDragStart: begin,
      onHorizontalDragUpdate: go,
      onHorizontalDragCancel: cancel,
      onHorizontalDragEnd: drop,
      child: child,
    );
    return MouseRegion(
      cursor: cursor,
      child: betweenOwners
          ? GestureDetector(
              supportedDevices: const {PointerDeviceKind.mouse},
              onPanStart: begin,
              onPanUpdate: go,
              onPanCancel: cancel,
              onPanEnd: drop,
              child: dragged,
            )
          : dragged,
    );
  }
}

final _fingers = PointerDeviceKind.values.toSet()
  ..remove(PointerDeviceKind.mouse);

/// One drag, from where it started.
class _Held {
  _Held(this.scrolledFrom, this.at, {required this.panel}) : _from = at;

  /// What has the mode, and can outlive the timeline.
  final BuildContext panel;

  final double scrolledFrom;
  final Offset _from;

  /// Where the pointer is on the screen.
  Offset at;

  /// Whether it went up or down so far that it is meant. From then on it goes
  /// to whatever the pointer is on. Before that others make room for it.
  bool lifted = false;
  double moved = 0;

  void to(Offset position) {
    at = position;
    if ((at.dy - _from.dy).abs() > 16) lifted = true;
  }

  void leaveMode() {
    if (!panel.mounted) return;
    ProviderScope.containerOf(
      panel,
      listen: false,
    ).read(currentInteractionModeProvider.notifier).normal();
  }

  /// The pixels per second that the timeline scrolls by itself.
  double scrolls = 0;
}

/// How quickly to scroll for a pointer at [x] on a timeline of [width]: faster
/// the further it is into the side.
double _scrollAt(double x, double width) {
  const side = 36.0;
  const fastest = 900.0;
  final reach = min(side, width / 6);
  final into = x < reach
      ? (x - reach) / reach
      : x > width - reach
      ? (x - width + reach) / reach
      : 0.0;
  return into.clamp(-1.0, 1.0) * fastest;
}
