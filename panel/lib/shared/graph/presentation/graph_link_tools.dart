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
    required this.onGo,
    super.key,
  });

  final GraphViewportController viewport;
  final GraphLayoutResult layout;
  final GraphLinking linking;

  /// The element whose outlets can be taken.
  final GraphIdentifier? element;

  /// The line whose tools show.
  final GraphPointedLine? line;
  final GraphLinkDraft? draft;
  final ValueChanged<GraphIdentifier> onHoverElement;

  /// Keeps the tools of a line while the pointer is on them.
  final ValueChanged<String?> onHoverLine;

  /// Follows a line that is drawn, with the pointer in global coordinates.
  final void Function(GraphOutlet outlet, Offset pointer, {GraphEdge? line})
  onDraft;

  /// Ends it: where it is, or not at all.
  final void Function({required bool cancelled}) onRelease;

  /// Goes to an end of the line that is out of sight.
  final ValueChanged<GraphIdentifier> onGo;

  /// Below this the elements are too small to aim at a part of them.
  static const smallest = 0.4;

  static const _handle = 30.0;

  /// How much of its handles shows while an element comes to its place. They
  /// belong to it, so there are none before it touches the page.
  static const _stands = Interval(ArrivalFeel.touches, 1);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => ListenableBuilder(
      listenable: viewport.transformation,
      builder: (context, _) => _build(context, Offset.zero & room.biggest),
    ),
  );

  Widget _build(BuildContext context, Rect view) {
    // A line that is drawn ends with the handle it began on.
    if (viewport.scale < smallest && draft == null) {
      return const SizedBox.expand();
    }
    Offset shown(Offset scene) =>
        MatrixUtils.transformPoint(viewport.transformation.value, scene);
    final placed = switch (draft?.outlet.element ?? element) {
      final id? => layout.placementsById[id],
      null => null,
    };
    // The end that is dragged stays, since it is what the pointer holds.
    final edge = switch (draft == null ? line?.id : draft?.line?.id) {
      final id? => layout.edge(id),
      null => null,
    };
    final outlet = edge == null ? null : linking.outletOf(edge.edge);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (placed != null && draft?.line == null)
          for (final outlet in linking.outletsOf(placed.id))
            _hold(
              placed,
              outlet,
              shown,
              child: (dot) => Opacity(
                opacity: _stands.transform(placed.presence),
                child: _Handle(
                  dot: dot,
                  label: linking.create == null
                      ? "Drag to connect ${outlet.label}"
                      : "Drag to connect ${outlet.label}, or click to add one",
                  icon: Icons.add_rounded,
                  onEnter: () => onHoverElement(placed.id),
                  onTap: linking.create == null
                      ? null
                      : () => unawaited(
                          linking.create!(context, outlet, _after(placed)),
                        ),
                  onDraft: (at) => onDraft(outlet, at),
                  onRelease: onRelease,
                ),
              ),
            ),
        if (edge != null && outlet != null) ...[
          _at(
            shown(edge.targetPoint),
            key: ValueKey(("end", edge.edge.id)),
            child: _Handle(
              dot: const Offset(_handle / 2, _handle / 2),
              label: "Drag to lead this line somewhere else",
              icon: Icons.drag_indicator_rounded,
              onEnter: () => onHoverLine(edge.edge.id),
              onDraft: (at) => onDraft(outlet, at, line: edge.edge),
              onRelease: onRelease,
            ),
          ),
        ],
        Positioned.fill(
          child: ComesAndGoes(
            child: edge == null || outlet == null || draft != null
                ? null
                : _tools(context, edge, outlet, shown, view),
          ),
        ),
      ],
    );
  }

  /// The room to take hold of [outlet]: next to the element, whose own corner
  /// resizes it, and up to the next outlet.
  Widget _hold(
    GraphPlacedElement placed,
    GraphOutlet outlet,
    Offset Function(Offset scene) shown, {
    required Widget Function(Offset dot) child,
  }) {
    final at = shown(_startOf(placed, outlet));
    var top = at.dy - _handle / 2;
    var bottom = at.dy + _handle / 2;
    for (final other in linking.outletsOf(placed.id)) {
      if (other.key == outlet.key) continue;
      final between = (shown(_startOf(placed, other)).dy + at.dy) / 2;
      if (between < at.dy) top = max(top, between);
      if (between > at.dy) bottom = min(bottom, between);
    }
    return Positioned(
      key: ValueKey((placed.id, outlet.key)),
      left: at.dx,
      top: top,
      width: _handle,
      height: max(12, bottom - top),
      child: child(Offset(_dot, at.dy - top)),
    );
  }

  /// How far its dot is from the side of the element.
  static const _dot = 9.0;

  static Offset _startOf(GraphPlacedElement placed, GraphOutlet outlet) =>
      Offset(
        placed.bounds.right,
        placed.bounds.top + placed.bounds.height * outlet.at,
      );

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

  /// Where the tools of [edge] stand in the scene, and how far from there on
  /// the screen. On a short line that is its middle. On a long one it is next
  /// to the pointer, since its middle may be far away or out of sight.
  (Offset, Offset) _place(
    GraphPlacedEdge edge,
    Offset Function(Offset scene) shown,
    Rect view,
  ) {
    var length = 0.0;
    for (var i = 1; i < edge.path.length; i++) {
      length += (edge.path[i] - edge.path[i - 1]).distance;
    }
    final middle = edge.ownMiddle;
    final touched = line?.at;
    if (touched == null ||
        length * viewport.scale < _long && view.contains(shown(middle))) {
      // A line with a handle of its own stays reachable by it.
      return (middle, Offset(0, edge.edge.handle == null ? 0 : -_beside));
    }
    final at = shown(touched);
    bool free(double beside) {
      final room = Rect.fromCenter(
        center: at + Offset(0, beside),
        width: 340,
        height: 34,
      );
      return view.contains(room.centerLeft.translate(0, beside.sign * 24)) &&
          !layout.paintOrder.any(
            (placed) => MatrixUtils.transformRect(
              viewport.transformation.value,
              placed.bounds,
            ).overlaps(room),
          );
    }

    final under = at.dy < 70 || !free(-_beside) && free(_beside);
    return (touched, Offset(0, under ? _beside : -_beside));
  }

  static const _long = 200.0;
  static const _beside = 32.0;

  Widget _tools(
    BuildContext context,
    GraphPlacedEdge edge,
    GraphOutlet outlet,
    Offset Function(Offset scene) shown,
    Rect view,
  ) {
    final (middle, beside) = _place(edge, shown, view);
    final at = shown(middle);
    GraphSignpost? far(GraphPlacedElement end) {
      final there = MatrixUtils.transformRect(
        viewport.transformation.value,
        end.bounds,
      );
      if (there.overlaps(view)) return null;
      final way = there.center - at;
      return GraphSignpost(
        to: end,
        side: way.dx.abs() >= way.dy.abs()
            ? (way.dx < 0 ? AxisDirection.left : AxisDirection.right)
            : (way.dy < 0 ? AxisDirection.up : AxisDirection.down),
        onPressed: () => onGo(end.id),
      );
    }

    final ends = [?far(edge.source), ?far(edge.target)];
    bool before(GraphSignpost post) => post.side == AxisDirection.left;
    final create = linking.create;
    Widget tool(String label, IconData icon, VoidCallback onPressed) =>
        Pressable(
          label: label,
          tooltip: label,
          radius: 8,
          onPressed: onPressed,
          child: SizedBox.square(dimension: 28, child: Icon(icon, size: 16)),
        );
    final bar = DecoratedBox(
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
    );
    return CustomSingleChildLayout(
      key: ValueKey(("tools", edge.edge.id)),
      delegate: _Around(at + beside),
      child: MouseRegion(
        onEnter: (_) => onHoverLine(edge.edge.id),
        onExit: (_) => onHoverLine(null),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            for (final end in ends)
              if (before(end)) Flexible(child: end),
            bar,
            for (final end in ends)
              if (!before(end)) Flexible(child: end),
          ],
        ),
      ),
    );
  }
}

/// Puts its child around a place, but always inside.
class _Around extends SingleChildLayoutDelegate {
  const _Around(this.center);

  final Offset center;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    double inside(double at, double room) =>
        clampDouble(at, 8, max(8, room - 8));
    return Offset(
      inside(center.dx - child.width / 2, size.width - child.width),
      inside(center.dy - child.height / 2, size.height - child.height),
    );
  }

  @override
  bool shouldRelayout(_Around before) => before.center != center;
}

/// A small round grip that a person drags a line from. When it goes away
/// halfway, such as when somebody deletes the element, the line is cancelled.
class _Handle extends HookWidget {
  const _Handle({
    required this.dot,
    required this.label,
    required this.icon,
    required this.onEnter,
    required this.onDraft,
    required this.onRelease,
    this.onTap,
  });

  /// Where the middle of its dot is in the room it takes.
  final Offset dot;
  final String label;
  final IconData icon;
  final VoidCallback onEnter;
  final VoidCallback? onTap;
  final ValueChanged<Offset> onDraft;
  final void Function({required bool cancelled}) onRelease;

  @override
  Widget build(BuildContext context) {
    final near = useState(false);
    final draws = useRef(false);
    void release({required bool cancelled}) {
      draws.value = false;
      onRelease(cancelled: cancelled);
    }

    final latestRelease = useRef(onRelease)..value = onRelease;
    useEffect(
      () => () {
        if (!draws.value) return;
        // Nothing can be told to build again while this goes away.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => latestRelease.value(cancelled: true),
        );
      },
      const [],
    );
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
            onPanStart: (start) {
              draws.value = true;
              onDraft(start.globalPosition);
            },
            onPanUpdate: (move) => onDraft(move.globalPosition),
            onPanEnd: (_) => release(cancelled: false),
            onPanCancel: () => release(cancelled: true),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fromRect(
                  rect: Rect.fromCircle(center: dot, radius: 11),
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
                          BoxShadow(
                            color: Surface.colorOf(context),
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: near.value
                          ? Icon(icon, size: 16, color: colors.onBrand)
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
