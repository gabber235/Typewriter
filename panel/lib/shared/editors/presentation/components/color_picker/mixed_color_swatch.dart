import "package:typewriter_panel/typewriter_panel.dart";

/// Represents several differing colors without inventing a shared color.
class MixedColorSwatch extends StatelessWidget {
  const MixedColorSwatch({super.key});

  static const _size = 24.0;

  @override
  Widget build(BuildContext context) => Checkerboard(
    borderRadius: context.shapes.smallBorderRadius,
    child: Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        borderRadius: context.shapes.smallBorderRadius,
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.remove_rounded,
        size: _size * 0.7,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}
