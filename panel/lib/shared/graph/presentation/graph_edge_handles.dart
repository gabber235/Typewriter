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
        final scene = viewport.transformation.value;
        Rect placeOf(GraphPlacedEdge line) => Rect.fromCenter(
          center: MatrixUtils.transformPoint(scene, line.ownMiddle),
          width: size,
          height: size,
        );
        // Where each end of a line is on its handle. What stands in something
        // else lands along with that.
        List<Offset> endsOf(GraphPlacedEdge line) => [
          for (final end in [line.source, line.target])
            MatrixUtils.transformPoint(
                  scene,
                  (shown.carrierOf(end) ?? end).bounds.topLeft,
                ) -
                placeOf(line).topLeft,
        ];
        return Stack(
          children: [
            for (final line in shown.visibleHandles(
              viewport.visible(room.biggest).inflate(size),
              retainedIds: {?SelectableScope.primaryFocusedId()?.id},
            ))
              Positioned.fromRect(
                key: ValueKey(line.edge.id),
                rect: placeOf(line),
                child: MouseRegion(
                  opaque: false,
                  onEnter: (_) => onPoint(line),
                  onExit: (_) => onPoint(null),
                  child: StandsWith(
                    places: endsOf(line),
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
