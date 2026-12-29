import "package:typewriter_panel/typewriter_panel.dart";

/// Edits an element for as long as a person drags [child].
///
/// What is held is pulled to what is near, and [HeldCommands.withoutSnapping]
/// lets it go free. With [both], or while [HeldCommands.bothEdges] is held, the
/// segment that the edge touches goes along. Both can change halfway a drag.
/// The timeline scrolls along while the pointer is at its side.
class TimelineDrag extends HookConsumerWidget {
  const TimelineDrag({
    required this.data,
    required this.mode,
    required this.start,
    required this.child,
    this.cursor = SystemMouseCursors.grab,
    this.both = false,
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

    void end(VoidCallback finish) {
      if (held.value == null) return;
      held.value = null;
      scrolling.stop();
      finish();
      ref.read(currentInteractionModeProvider.notifier).normal();
    }

    return MouseRegion(
      cursor: cursor,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          final edit = start();
          if (edit == null) return;
          held.value = _Held(controller.horizontalOffset);
          unawaited(scrolling.start());
          controller.startInteractionSession(
            previews: [edit.own],
            neighbour: edit.neighbour,
            snapping: data.snappingFor(edit.own.id),
          );
          ref.read(currentInteractionModeProvider.notifier).setMode(mode);
        },
        onHorizontalDragUpdate: (details) {
          final drag = held.value;
          if (drag == null) return;
          final plane = context
              .findAncestorRenderObjectOfType<RenderTimelinePlane>();
          drag
            ..moved += details.delta.dx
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
        },
        onHorizontalDragCancel: () => end(controller.cancelInteraction),
        onHorizontalDragEnd: (_) => end(data.onCommitPreview),
        child: child,
      ),
    );
  }
}

/// One drag, from where it started.
class _Held {
  _Held(this.scrolledFrom);

  final double scrolledFrom;
  double moved = 0;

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
