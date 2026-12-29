import "package:typewriter_panel/typewriter_panel.dart";

/// How long the look of an element takes to change.
const _change = Duration(milliseconds: 140);

/// Adds move and edge resize gestures to a caller rendered segment.
///
/// An edge moves by itself, also when it touches the next segment. Where two
/// touch they share one seam, which moves both. The pointer and the grips on the
/// edges tell which of the two a drag will do before it starts. Saving and
/// recovery belong to the caller of the timeline.
class TimelineSegmentSurface extends StatelessWidget {
  const TimelineSegmentSurface({
    required this.data,
    required this.child,
    required this.fillColor,
    required this.outlineColor,
    required this.outlineWidth,
    required this.gripColor,
    super.key,
  });

  final TimelineElementBuildData data;
  final Widget child;
  final Color fillColor;
  final Color outlineColor;
  final double outlineWidth;
  final Color gripColor;

  @override
  Widget build(BuildContext context) {
    final style = data.style;
    final id = data.element.id;
    final placed = data.placed;
    final nested = placed.element.parentId != null;
    final round = Radius.circular(min(nested ? 5 : 8, placed.rowHeight * 0.4));
    final radius = BorderRadius.horizontal(
      left: placed.around.joinsBefore ? Radius.zero : round,
      right: placed.around.joinsAfter ? Radius.zero : round,
    );
    final held = data.isPrimaryPreview;
    // A short segment stays more than its edges.
    final handle = min(style.edgeHandleWidth, data.placed.rect.width / 4);
    // Some ground of what holds it stays in sight, also where they start or end
    // together.
    final inset = [
      style.lanes.gap * 0.75,
      placed.rect.width / 4,
      placed.rowHeight / 4,
    ].min;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          // It reaches under the next one, so no ground shines through between
          // two half pixels.
          right: placed.around.joinsAfter ? -0.5 : 0,
          child: TimelineDrag(
            data: data,
            mode: const TimelineMoveMode(),
            betweenOwners: true,
            start: () => switch (data.resolveMovePreview(id)) {
              final preview? => TimelineResize(preview),
              null => null,
            },
            child: AnimatedContainer(
              duration: _change,
              margin: EdgeInsets.only(
                left: placed.around.startsOwner ? inset : 0,
                right: placed.around.endsOwner ? inset : 0,
              ),
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: context.colors.shadow.withValues(
                      alpha: held ? 0.22 : 0,
                    ),
                    blurRadius: held ? 14 : 0,
                    offset: Offset(0, held ? 5 : 0),
                  ),
                ],
              ),
              foregroundDecoration: BoxDecoration(
                border: Border.all(
                  color: outlineWidth == 0
                      ? outlineColor.withValues(alpha: 0)
                      : outlineColor,
                  width: outlineWidth,
                  style: outlineWidth == 0
                      ? BorderStyle.none
                      : BorderStyle.solid,
                ),
                borderRadius: radius,
              ),
              child: IgnorePointer(child: child),
            ),
          ),
        ),
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: 1,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: placed.around.joinsBefore ? 0.55 : 0,
              duration: _change,
              child: ColoredBox(color: gripColor),
            ),
          ),
        ),
        for (final atStart in [true, false])
          Positioned(
            left: atStart ? 0 : null,
            right: atStart ? null : 0,
            top: 0,
            bottom: 0,
            width: handle,
            child: _Edge(
              data: data,
              edge: TimelineEdge(id, atStart: atStart),
              width: handle,
              gripColor: gripColor,
            ),
          ),
      ],
    );
  }
}

/// One side of a segment, with the seam at its outside when it touches another.
class _Edge extends StatelessWidget {
  const _Edge({
    required this.data,
    required this.edge,
    required this.width,
    required this.gripColor,
  });

  final TimelineElementBuildData data;
  final TimelineEdge edge;
  final double width;
  final Color gripColor;

  /// How much of a segment belongs to the seam with the next one.
  static const _seam = 4.0;

  @override
  Widget build(BuildContext context) {
    final neighbour = data.neighbourOf(edge);
    final seam = neighbour == null ? 0.0 : min(_seam, width / 2);
    Widget handle({required bool both}) =>
        _EdgeHandle(data: data, edge: edge, neighbour: neighbour, both: both);
    return Stack(
      children: [
        Positioned.fill(
          left: edge.atStart ? seam : 0,
          right: edge.atStart ? 0 : seam,
          child: handle(both: false),
        ),
        if (seam > 0)
          Positioned(
            left: edge.atStart ? 0 : null,
            right: edge.atStart ? null : 0,
            top: 0,
            bottom: 0,
            width: seam,
            child: handle(both: true),
          ),
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: data.controller.pointedEdge,
              builder: (context, pointed, _) => _Grip(
                shown: pointed?.shows(edge) ?? false,
                color: gripColor,
                longest: data.placed.rect.height * 0.6,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EdgeHandle extends HookWidget {
  const _EdgeHandle({
    required this.data,
    required this.edge,
    required this.neighbour,
    required this.both,
  });

  final TimelineElementBuildData data;
  final TimelineEdge edge;
  final TimelineEdge? neighbour;
  final bool both;

  @override
  Widget build(BuildContext context) {
    final controller = data.controller;
    // Moving them apart takes the neighbour away. The drag still has it.
    final touched = useRef(neighbour);
    if (!controller.inPreview) touched.value = neighbour;
    void point({required bool together}) => controller.pointedEdge.value =
        TimelinePointedEdge(edge, neighbour: together ? touched.value : null);
    return MouseRegion(
      onEnter: (_) {
        if (!controller.inPreview) point(together: both);
      },
      onExit: (_) {
        if (!controller.inPreview) controller.pointedEdge.value = null;
      },
      child: TimelineDrag(
        data: data,
        mode: TimelineResizeMode(mode: edge.mode),
        cursor: both
            ? SystemMouseCursors.resizeColumn
            : SystemMouseCursors.resizeLeftRight,
        start: () => data.resolveResize(edge),
        both: both,
        onTogether: (together) => point(together: together),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// The short bar on an edge that a drag would move.
class _Grip extends StatelessWidget {
  const _Grip({
    required this.shown,
    required this.color,
    required this.longest,
  });

  final bool shown;
  final Color color;
  final double longest;

  @override
  Widget build(BuildContext context) => Center(
    child: AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: _change,
      child: AnimatedContainer(
        duration: _change,
        curve: Curves.easeOutCubic,
        width: 4,
        height: min(shown ? 22 : 10, longest),
        decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
      ),
    ),
  );
}
