import "package:typewriter_panel/typewriter_panel.dart";

/// Points along each line of an element whose other end is out of sight, at
/// the edge where that line leaves the view, and goes there when pressed.
///
/// The keyboard has [BoardCommands.followLine] for the same.
class GraphSignposts extends StatelessWidget {
  const GraphSignposts({
    required this.viewport,
    required this.layout,
    required this.from,
    required this.onGo,
    super.key,
  });

  final GraphViewportController viewport;
  final GraphLayoutResult layout;

  /// The element whose lines are followed, or null for none.
  final GraphIdentifier? from;
  final ValueChanged<GraphIdentifier> onGo;

  /// More of them would hide the page they lead through.
  static const most = 6;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => ListenableBuilder(
      listenable: viewport.transformation,
      builder: (context, _) {
        final placed = layout.placementsById[from];
        final posts = placed == null
            ? const <_Post>[]
            : _posts(placed, room.biggest);
        return ComesAndGoes(
          child: placed == null
              ? null
              : Stack(
                  key: ValueKey(placed.id),
                  children: [
                    for (final line in layout.edges)
                      if (line.edge.source == from || line.edge.target == from)
                        Positioned.fill(
                          key: ValueKey(line.edge.id),
                          child: ComesAndGoes(
                            child: switch (posts.firstWhereOrNull(
                              (it) => it.line == line.edge.id,
                            )) {
                              final post? => _shown(post, room.biggest),
                              null => null,
                            },
                          ),
                        ),
                  ],
                ),
        );
      },
    ),
  );

  Widget _shown(_Post post, Size room) => Stack(
    children: [
      Positioned(
        left: switch (post.side) {
          AxisDirection.left => _Post.edge,
          AxisDirection.right => null,
          _ => post.at - GraphSignpost.widest / 2,
        },
        right: post.side == AxisDirection.right ? _Post.edge : null,
        top: switch (post.side) {
          AxisDirection.up => _Post.edge,
          AxisDirection.down => null,
          _ => post.at - GraphSignpost.height / 2,
        },
        bottom: post.side == AxisDirection.down ? _Post.edge : null,
        width: axisDirectionToAxis(post.side) == Axis.vertical
            ? GraphSignpost.widest
            : null,
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: GraphSignpost(
            to: post.to,
            side: post.side,
            onPressed: () => onGo(post.to.id),
          ),
        ),
      ),
    ],
  );

  List<_Post> _posts(GraphPlacedElement placed, Size room) {
    final view = Offset.zero & room;
    final scene = viewport.transformation.value;
    if (!MatrixUtils.transformRect(scene, placed.bounds).overlaps(view)) {
      return const [];
    }
    final posts = <_Post>[];
    for (final line in layout.edges) {
      final leaves = line.edge.source == placed.id;
      if (!leaves && line.edge.target != placed.id) continue;
      final to = leaves ? line.target : line.source;
      if (to.id == placed.id ||
          MatrixUtils.transformRect(scene, to.bounds).overlaps(view)) {
        continue;
      }
      final (at, side) = _leaves([
        for (final corner in leaves ? line.path : line.path.reversed)
          MatrixUtils.transformPoint(scene, corner),
      ], view);
      posts.add(_Post(line: line.edge.id, to: to, side: side, at: at));
    }
    return [
      for (final side in AxisDirection.values)
        ..._apart(
          posts.where((post) => post.side == side).take(most).toList(),
          room,
        ),
    ].take(most).toList();
  }

  /// Where a line along [corners] first crosses the edge of [view].
  static (double, AxisDirection) _leaves(List<Offset> corners, Rect view) {
    for (var i = 1; i < corners.length; i++) {
      final from = corners[i - 1];
      final to = corners[i];
      if (view.contains(to)) continue;
      final way = to - from;
      // A line runs straight across or straight down.
      if (way.dx.abs() >= way.dy.abs()) {
        return (
          from.dy,
          to.dx < view.left ? AxisDirection.left : AxisDirection.right,
        );
      }
      return (
        from.dx,
        to.dy < view.top ? AxisDirection.up : AxisDirection.down,
      );
    }
    return (view.center.dy, AxisDirection.right);
  }

  /// Keeps [posts] on one side off each other and off what stands in the
  /// corners of a page.
  static List<_Post> _apart(List<_Post> posts, Size room) {
    if (posts.isEmpty) return posts;
    final across = axisDirectionToAxis(posts.first.side) == Axis.horizontal;
    final step = across ? GraphSignpost.height + 6 : GraphSignpost.widest + 6;
    final least = step / 2 + 12;
    final below = posts.first.side == AxisDirection.down;
    final most = across
        ? room.height -
              least -
              (posts.first.side == AxisDirection.left
                      ? GraphCorner.map
                      : GraphCorner.bar)
                  .height
        : room.width - least;
    final first = below ? least + GraphCorner.map.width : least;
    final end = max(first, most);
    final sorted = posts.sortedBy<num>((post) => post.at);
    final places = <double>[];
    for (final post in sorted) {
      places.add(
        max(
          clampDouble(post.at, first, end),
          places.isEmpty ? first : places.last + step,
        ),
      );
    }
    final over = max(0, places.last - end);
    return [
      for (final (index, post) in sorted.indexed)
        post.copyWith(at: places[index] - over),
    ];
  }
}

/// One signpost: along [line] to an element beyond that [side] of the view.
class _Post {
  const _Post({
    required this.line,
    required this.to,
    required this.side,
    required this.at,
  });

  /// How far they stay from the edge.
  static const edge = 14.0;

  final String line;
  final GraphPlacedElement to;
  final AxisDirection side;

  /// How far along that side it stands.
  final double at;

  _Post copyWith({required double at}) =>
      _Post(line: line, to: to, side: side, at: at);
}

/// The name of an element out of sight, in the colors of its card, with an
/// arrow to where it is.
class GraphSignpost extends StatelessWidget {
  const GraphSignpost({
    required this.to,
    required this.side,
    required this.onPressed,
    super.key,
  });

  static const height = 32.0;
  static const widest = 190.0;

  final GraphPlacedElement to;
  final AxisDirection side;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final sketch = to.element.sketch;
    final colors = context.colors;
    final ink = sketch?.ink ?? colors.contentPrimary;
    final name = sketch?.label ?? "the other end";
    final arrow = Icon(
      switch (side) {
        AxisDirection.left => Icons.arrow_back_rounded,
        AxisDirection.right => Icons.arrow_forward_rounded,
        AxisDirection.up => Icons.arrow_upward_rounded,
        AxisDirection.down => Icons.arrow_downward_rounded,
      },
      size: 18,
      color: ink,
    );
    return ExcludeFocus(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: sketch?.ground ?? colors.surface,
          shape: const StadiumBorder(),
          shadows: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: 0.24),
              offset: const Offset(0, 3),
              blurRadius: 10,
            ),
          ],
        ),
        child: Pressable(
          label: "Go to $name",
          radius: height / 2,
          onPressed: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: height,
              maxWidth: widest,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (side != AxisDirection.right) arrow,
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: MediaQuery.textScalerOf(context)
                          .clamp(maxScaleFactor: 1.4),
                      style: context.theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        height: 1.2,
                        color: ink,
                        fontVariations: const [.weight(600)],
                      ),
                    ),
                  ),
                  if (side == AxisDirection.right) arrow,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades [child] in when there is one, and out when there is none or another.
///
/// What comes back while it still goes comes anew, beside the one that goes.
class ComesAndGoes extends HookWidget {
  const ComesAndGoes({required this.child, super.key});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final shown = useRef<(int, Widget?)>((0, null));
    final (times, before) = shown.value;
    final now = child;
    final stays =
        before != null && now != null && Widget.canUpdate(before, now);
    final time = stays ? times : times + 1;
    shown.value = (time, now);
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (now, before) =>
          Stack(fit: StackFit.expand, children: [...before, ?now]),
      child: now == null ? null : KeyedSubtree(key: ValueKey(time), child: now),
    );
  }
}
