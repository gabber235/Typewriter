import "package:typewriter_panel/typewriter_panel.dart";

/// What a person can take hold of to change the lines of a [Graph]: a handle
/// at every outlet of the element they point at, and the tools of the line
/// under the pointer. It lies over the graph and keeps its size at every zoom.
class GraphLinkTools extends StatelessWidget {
  const GraphLinkTools({
    required this.viewport,
    required this.layout,
    required this.linking,
    required this.element,
    required this.line,
    required this.draft,
    required this.onHoverElement,
    required this.onHoverLine,
    required this.onDraft,
    required this.onRelease,
    super.key,
  });

  final GraphViewportController viewport;
  final GraphLayoutResult layout;
  final GraphLinking linking;

  /// The element whose outlets can be taken.
  final GraphIdentifier? element;

  /// The line whose tools show.
  final String? line;
  final GraphLinkDraft? draft;
  final ValueChanged<GraphIdentifier> onHoverElement;

  /// Keeps the tools of a line while the pointer is on them.
  final ValueChanged<String?> onHoverLine;

  /// Follows a line that is drawn, with the pointer in global coordinates.
  final void Function(GraphOutlet outlet, Offset pointer, {GraphEdge? line})
  onDraft;

  /// Ends it: where it is, or not at all.
  final void Function({required bool cancelled}) onRelease;

  /// Below this the elements are too small to aim at a part of them.
  static const smallest = 0.4;

  static const _handle = 30.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: viewport.transformation,
    builder: (context, _) {
      if (viewport.scale < smallest) return const SizedBox.expand();
      Offset shown(Offset scene) =>
          MatrixUtils.transformPoint(viewport.transformation.value, scene);
      final placed = switch (draft?.outlet.element ?? element) {
        final id? => layout.placementsById[id],
        null => null,
      };
      // The end that is dragged stays, since it is what the pointer holds.
      final edge = switch (draft == null ? line : draft?.line?.id) {
        final id? => layout.edge(id),
        null => null,
      };
      final outlet = edge == null ? null : linking.outletOf(edge.edge);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (placed != null && draft?.line == null)
            for (final outlet in linking.outletsOf(placed.id))
              _at(
                shown(_startOf(placed, outlet)),
                key: ValueKey((placed.id, outlet.key)),
                child: _Handle(
                  label: linking.create == null
                      ? "Drag to connect ${outlet.label}"
                      : "Drag to connect ${outlet.label}, or click to add one",
                  icon: Icons.add_rounded,
                  onEnter: () => onHoverElement(placed.id),
                  onTap: linking.create == null
                      ? null
                      : () => unawaited(
                          linking.create!(
                            context,
                            outlet,
                            _after(placed),
                            pointer: _onScreen(
                              context,
                              shown(_startOf(placed, outlet)),
                            ),
                          ),
                        ),
                  onDraft: (at) => onDraft(outlet, at),
                  onRelease: onRelease,
                ),
              ),
          if (edge != null && outlet != null) ...[
            _at(
              shown(edge.targetPoint),
              key: ValueKey(("end", edge.edge.id)),
              child: _Handle(
                label: "Drag to lead this line somewhere else",
                icon: Icons.drag_indicator_rounded,
                onEnter: () => onHoverLine(edge.edge.id),
                onDraft: (at) => onDraft(outlet, at, line: edge.edge),
                onRelease: onRelease,
              ),
            ),
            if (draft == null) _tools(context, edge, outlet, shown),
          ],
        ],
      );
    },
  );

  static Offset _startOf(GraphPlacedElement placed, GraphOutlet outlet) =>
      Offset(
        placed.bounds.right,
        placed.bounds.top + placed.bounds.height * outlet.at,
      );

  /// Where [at], in these tools, is on the screen.
  static Offset _onScreen(BuildContext context, Offset at) =>
      switch (context.findRenderObject()) {
        final RenderBox box when box.hasSize => box.localToGlobal(at),
        _ => at,
      };

  /// The free room right of an element, for what follows it.
  Offset _after(GraphPlacedElement placed) =>
      Offset(
            placed.bounds.right + placed.bounds.width / 2,
            placed.bounds.center.dy,
          ) /
          layout.data.cellSize +
      const Offset(2, 0);

  Widget _at(Offset center, {required Key key, required Widget child}) =>
      Positioned(
        key: key,
        left: center.dx - _handle / 2,
        top: center.dy - _handle / 2,
        width: _handle,
        height: _handle,
        child: child,
      );

  Widget _tools(
    BuildContext context,
    GraphPlacedEdge edge,
    GraphOutlet outlet,
    Offset Function(Offset scene) shown,
  ) {
    final middle = edge.ownMiddle;
    final at = shown(middle);
    final create = linking.create;
    Widget tool(String label, IconData icon, VoidCallback onPressed) =>
        Pressable(
          label: label,
          tooltip: label,
          radius: 8,
          onPressed: onPressed,
          child: SizedBox.square(dimension: 28, child: Icon(icon, size: 16)),
        );
    return Positioned(
      key: ValueKey(("tools", edge.edge.id)),
      left: at.dx,
      top: at.dy,
      child: Slide(
        position: const AlwaysStoppedAnimation(Offset(-0.5, -0.5)),
        child: MouseRegion(
          onEnter: (_) => onHoverLine(edge.edge.id),
          onExit: (_) => onHoverLine(null),
          child: Rises(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: context.colors.shadow.withValues(alpha: 0.16),
                    offset: const Offset(0, 2),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (create != null)
                      tool(
                        "Add something in between",
                        Icons.add_rounded,
                        () => unawaited(
                          create(
                            context,
                            outlet,
                            middle / layout.data.cellSize,
                            pointer: _onScreen(context, at),
                            into: edge.edge,
                          ),
                        ),
                      ),
                    tool(
                      "Cut this line",
                      Icons.content_cut_rounded,
                      () => linking.cut(edge.edge),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small round grip that a person drags a line from.
class _Handle extends HookWidget {
  const _Handle({
    required this.label,
    required this.icon,
    required this.onEnter,
    required this.onDraft,
    required this.onRelease,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onEnter;
  final VoidCallback? onTap;
  final ValueChanged<Offset> onDraft;
  final void Function({required bool cancelled}) onRelease;

  @override
  Widget build(BuildContext context) {
    final near = useState(false);
    final still = MediaQuery.disableAnimationsOf(context);
    final colors = context.colors;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        onEnter: (_) {
          near.value = true;
          onEnter();
        },
        onExit: (_) => near.value = false,
        child: Semantics(
          button: onTap != null,
          label: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTap: onTap,
            onPanStart: (start) => onDraft(start.globalPosition),
            onPanUpdate: (move) => onDraft(move.globalPosition),
            onPanEnd: (_) => onRelease(cancelled: false),
            onPanCancel: () => onRelease(cancelled: true),
            child: Center(
              child: AnimatedContainer(
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                width: near.value ? 22 : 12,
                height: near.value ? 22 : 12,
                decoration: BoxDecoration(
                  color: colors.selection,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: Surface.colorOf(context), spreadRadius: 2),
                  ],
                ),
                child: near.value
                    ? Icon(icon, size: 16, color: colors.onBrand)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
