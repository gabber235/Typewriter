import "package:typewriter_panel/typewriter_panel.dart";

/// Says something under the elements of a [GraphTrail], in the scene, so it
/// grows and moves with them. Unlike what an element draws beyond its edge, it
/// can be pressed.
class GraphTrailNotes extends StatelessWidget {
  const GraphTrailNotes({
    required this.trail,
    required this.film,
    required this.layout,
    required this.viewport,
    required this.noteOf,
    required this.sizes,
    super.key,
  });

  final GraphTrail? trail;

  /// How much of the [GraphFilm] shows.
  final double film;
  final GraphLayoutResult layout;
  final GraphViewportController viewport;
  final Widget? Function(BuildContext context, GraphIdentifier id) noteOf;

  /// How large each note is, which it tells here once it is laid out.
  final ValueNotifier<Map<GraphIdentifier, Size>> sizes;

  /// Where a note begins, from the bottom left of its element.
  static const _from = Offset(4, 7);

  /// Where a note of [size] is under [placed], in the scene.
  static Rect placeOf(GraphPlacedElement placed, Size size) =>
      placed.bounds.bottomLeft + _from & size;

  /// Smaller than this nobody reads them.
  static const _readable = 0.6;

  @override
  Widget build(BuildContext context) {
    final trail = this.trail;
    final bounds = layout.bounds;
    if (trail == null || bounds == null || film == 0) {
      return const SizedBox.expand();
    }
    final notes = SizedBox.fromSize(
      // The last row has its notes below it.
      size: bounds.size + const Offset(0, 200),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final id in trail.elements.keys)
            if (layout.placementsById[id] case final placed?)
              if (noteOf(context, id) case final note?)
                Positioned(
                  key: ValueKey(id),
                  left: placed.bounds.left - bounds.left + _from.dx,
                  top: placed.bounds.bottom - bounds.top + _from.dy,
                  width: placed.bounds.width,
                  // It lands as one with its element.
                  child: Lands(
                    along: layout.carrierOf(placed)?.id ?? id,
                    within: (layout.carrierOf(placed) ?? placed).bounds.shift(
                      -placed.bounds.bottomLeft - _from,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: TellsSize(
                        onSize: (size) =>
                            sizes.value = {...sizes.value, id: size},
                        child: note,
                      ),
                    ),
                  ),
                ),
        ],
      ),
    );
    return ClipRect(
      child: ListenableBuilder(
        listenable: viewport.transformation,
        child: RepaintBoundary(child: notes),
        builder: (context, child) {
          final shows =
              film *
              clampDouble((viewport.scale - _readable + 0.08) / 0.08, 0, 1);
          return IgnorePointer(
            ignoring: shows < 1,
            child: Opacity(
              opacity: shows,
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: 0,
                minHeight: 0,
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: Transform(
                  transform: viewport.transformation.value.clone()
                    ..translateByDouble(bounds.left, bounds.top, 0, 1),
                  child: child,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
