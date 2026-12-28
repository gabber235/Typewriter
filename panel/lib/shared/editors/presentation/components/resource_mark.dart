import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The icon of a resource on a tile in its accent.
///
/// The form of the tile tells the part it plays: round is where something
/// begins, on its point is where one of several ways is chosen, and all others
/// are square. So kinds with one accent still differ at a glance.
class ResourceMark extends StatelessWidget {
  const ResourceMark({
    required this.appearance,
    required this.kind,
    required this.ground,
    this.flow = ResourceFlow.goesOn,
    this.size = 34,
    super.key,
  });

  final skir.ResourceAppearance appearance;

  /// Its first letter stands in for an icon that is not there.
  final String kind;

  /// What the tile stands on.
  final Color ground;
  final ResourceFlow flow;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final accent = appearance.accentColor;
    // The accent is chosen for a surface, so it moves towards the text.
    final ink = Color.lerp(
      accent,
      context.colors.contentPrimary,
      dark ? 0.3 : 0.18,
    )!;
    final fill = Color.alphaBlend(
      accent.withValues(alpha: dark ? 0.26 : 0.16),
      ground,
    );
    final chooses = flow == ResourceFlow.chooses;
    final side = chooses ? size * 0.78 : size;
    final tile = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(switch (flow) {
          ResourceFlow.begins => size / 2,
          ResourceFlow.goesOn => size * 0.2,
          ResourceFlow.chooses => size * 0.14,
        }),
      ),
      child: SizedBox.square(dimension: side),
    );
    final icon = size * (chooses ? 0.5 : 0.58);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (chooses) Transform.rotate(angle: pi / 4, child: tile) else tile,
          ResourceIcon(
            icon: appearance.icon,
            color: ink,
            size: icon,
            standIn: _Initial(kind: kind, color: ink, size: icon),
          ),
        ],
      ),
    );
  }
}

/// The first letter of a kind. It waits a moment, so an icon that comes soon
/// is the first a person sees.
class _Initial extends StatelessWidget {
  const _Initial({required this.kind, required this.color, required this.size});

  final String kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = kind.trim().characters.firstOrNull?.toUpperCase();
    if (letter == null) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: const Interval(0.6, 1, curve: Curves.easeOut),
      builder: (context, shows, letter) =>
          Opacity(opacity: shows, child: letter),
      child: Center(
        child: Text(
          letter,
          textScaler: TextScaler.noScaling,
          style: context.theme.textTheme.titleSmall?.copyWith(
            fontSize: max(12, size * 0.8),
            height: 1,
            fontVariations: const [.weight(700)],
            color: color,
          ),
        ),
      ),
    );
  }
}
