import "package:typewriter_panel/typewriter_panel.dart";

/// The opaque color behind the text of an input with [decoration] at [context].
///
/// Follows the theme's input defaults where [decoration] leaves them open. An
/// input without a fill shows the surface below it.
Color inputFillOf(
  BuildContext context, {
  InputDecoration decoration = const InputDecoration(),
}) {
  final theme = Theme.of(context);
  final surface = Surface.colorOf(context);
  if (!(decoration.filled ?? theme.inputDecorationTheme.filled)) return surface;
  final fill =
      decoration.fillColor ??
      theme.inputDecorationTheme.fillColor ??
      theme.colorScheme.surfaceContainerHighest;
  return Color.alphaBlend(fill, surface);
}
