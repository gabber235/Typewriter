import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The icon of a resource. The first letter of its kind stands in for an icon
/// that is not there.
///
/// It takes its size and color from the [ResourceRoom] around it, where it has
/// none of its own.
class ResourceMark extends StatelessWidget {
  const ResourceMark({
    required this.appearance,
    this.color,
    this.size,
    super.key,
  });

  final skir.ResourceAppearance appearance;
  final Color? color;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final room = ResourceRoom.maybeOf(context);
    final color = this.color ?? room?.ink ?? Surface.foregroundOf(context);
    final size = this.size ?? room?.mark ?? 25;
    return ResourceIcon(
      icon: appearance.icon,
      color: color,
      size: size,
      standIn: _Initial(kind: appearance.kind, color: color, size: size),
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
