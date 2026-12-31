import "package:typewriter_panel/typewriter_panel.dart";

/// What stands in the corner over a graph, such as its small map. It goes away
/// while one of [cards] lies under it, so a person always sees what they work
/// with, and steps back while they are [Carrying] something. Everything in it has a
/// key as well.
class GraphCorner extends HookWidget {
  const GraphCorner({
    required this.viewport,
    required this.size,
    required this.area,
    required this.cards,
    required this.child,
    this.hand,
    this.sizes,
    super.key,
  });

  /// The room the small map takes above the bar in the corner.
  static const map = Size(200, 192);

  /// The room of the bar alone.
  static const bar = Size(190, 68);

  final GraphViewportController viewport;

  /// The place of the graph on the page.
  final Size size;

  /// How much of the corner [child] takes.
  final Size area;

  /// What a person works with, in the scene.
  final List<Rect> Function() cards;

  /// Tells when [cards] became other ones without a new build.
  final Listenable? sizes;

  /// How far a person moved [cards] while they hold them.
  final ValueListenable<Offset>? hand;
  final Widget child;

  /// The part of a graph of [size] that [area] takes in its corner.
  static Rect of(Size size, Size area) =>
      Rect.fromLTRB(0, size.height - area.height, area.width, size.height);

  @override
  Widget build(BuildContext context) {
    final corner = of(size, area);
    final carries = Carrying.of(context);
    final aside = useListenableSelector(
      Listenable.merge([viewport.transformation, ?hand, ?sizes]),
      () => cards().any(
        (card) => MatrixUtils.transformRect(
          viewport.transformation.value,
          card.shift(hand?.value ?? Offset.zero),
        ).overlaps(corner),
      ),
    );
    return IgnorePointer(
      ignoring: aside || carries,
      child: AnimatedOpacity(
        opacity: aside
            ? 0
            : carries
            ? StepsAside.shade
            : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: child,
      ),
    );
  }
}
