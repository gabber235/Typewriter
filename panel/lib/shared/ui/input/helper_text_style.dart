import "package:typewriter_panel/typewriter_panel.dart";

/// The style of the help under an input, readable on the surface at [context].
///
/// Enabled text keeps the theme's quiet color where that reads well, and moves
/// only as far from the surface as it needs elsewhere. Disabled text stays dim.
WidgetStateTextStyle helperTextStyleOf(BuildContext context) {
  final theme = Theme.of(context);
  final style =
      theme.inputDecorationTheme.helperStyle ?? theme.textTheme.bodySmall!;
  final surface = Surface.colorOf(context);
  return WidgetStateTextStyle.resolveWith((states) {
    final resolved = WidgetStateProperty.resolveAs(style, states);
    if (states.contains(WidgetState.disabled)) return resolved;
    return resolved.copyWith(color: resolved.color?.readableOn(surface));
  });
}
