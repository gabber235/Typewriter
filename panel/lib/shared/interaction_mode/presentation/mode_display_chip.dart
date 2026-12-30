import "package:typewriter_panel/typewriter_panel.dart";

/// Renders the compact, shared app bar treatment for an interaction mode.
///
/// [label] is uppercased for presentation. [color] must stay readable on
/// [backgroundColor], which a mode usually derives with
/// [ModeTintContext.modeTint].
class ModeDisplayChip extends StatelessWidget {
  const ModeDisplayChip({
    required this.label,
    required this.color,
    required this.backgroundColor,
    super.key,
  });

  /// Text shown in uppercase inside the chip.
  final String label;

  /// Text color.
  final Color color;

  /// Opaque fill behind the text.
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space2,
        vertical: context.spacing.space1,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: context.shapes.smallBorderRadius,
      ),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall!.copyWith(color: color),
      ),
    );
  }
}

/// Derives the background of a [ModeDisplayChip] from the current theme.
extension ModeTintContext on BuildContext {
  /// A quiet fill of [seed] over the app bar canvas.
  Color modeTint(Color seed) => Color.alphaBlend(
    seed.withValues(alpha: isDarkMode ? 0.16 : 0.12),
    colors.canvas,
  );
}
