import "package:typewriter_panel/typewriter_panel.dart";

/// The handles of the lines in view, by which a person reaches a line. They
/// lie over the graph and keep their size at every zoom.
class GraphEdgeHandles extends StatelessWidget {
  const GraphEdgeHandles({
    required this.viewport,
    required this.layout,
    required this.hold,
    required this.onPoint,
    super.key,
  });

  final GraphViewportController viewport;
  final GraphLayoutResult layout;

  /// Where the hand is with what [layout] says moves.
  final ValueListenable<GraphHold> hold;

  /// Tells which line a pointer is on by its handle, which lies over the line
  /// and so keeps the pointer from it. Null once it left.
  final ValueChanged<GraphPlacedEdge?> onPoint;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => ListenableBuilder(
      listenable: Listenable.merge([viewport.transformation, hold]),
      builder: (context, _) {
        // So far away they would hide the lines they are for.
        if (viewport.scale < GraphLinkTools.smallest) {
          return const SizedBox.expand();
        }
        final shown = hold.value.by == Offset.zero
            ? layout
            : layout.holding(layout.movingIds, hold.value.by);
        const size = GraphPlacedEdge.handleSize;
        return Stack(
          children: [
            for (final line in shown.visibleHandles(
              viewport.visible(room.biggest).inflate(size),
              retainedIds: {?SelectableScope.primaryFocusedId()?.id},
            ))
              Positioned.fromRect(
                key: ValueKey(line.edge.id),
                rect: Rect.fromCenter(
                  center: MatrixUtils.transformPoint(
                    viewport.transformation.value,
                    line.ownMiddle,
                  ),
                  width: size,
                  height: size,
                ),
                child: MouseRegion(
                  opaque: false,
                  onEnter: (_) => onPoint(line),
                  onExit: (_) => onPoint(null),
                  // It comes with the element that its line leaves.
                  child: Lands(
                    along: line.edge.source,
                    child: Opacity(
                      opacity: line.presence,
                      child: _Handle(builder: line.edge.handle!),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// Stays the same widget while the view moves.
class _Handle extends HookWidget {
  const _Handle({required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) =>
      useMemoized(() => Builder(builder: builder), [builder]);
}
