import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What is left of a tinted ground that others lie on when it is too far away
/// to read.
GraphSketch groundSketch(
  BuildContext context,
  skir.ResourceAppearance appearance, {
  Color? mark,
}) {
  final accent = appearance.accentColor;
  final dark = Theme.brightnessOf(context) == Brightness.dark;
  final hue = HSLColor.fromColor(accent.withValues(alpha: 1));
  return GraphSketch(
    label: appearance.name,
    ground: accent.withValues(alpha: dark ? 0.15 : 0.13),
    ink: hue
        .withLightness(dark ? 0.76 : 0.32)
        .withSaturation(hue.saturation * 0.75)
        .toColor(),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(22)),
    ),
    labelAt: const Offset(18, 22),
    labelSize: 15,
    mark: mark,
  );
}

/// What is left of a sheet with words on it when it is too far away to read.
GraphSketch sheetSketch(
  BuildContext context,
  skir.ResourceAppearance appearance, {
  Color? mark,
}) {
  final dark = Theme.brightnessOf(context) == Brightness.dark;
  return GraphSketch(
    label: appearance.name,
    ground: Color.alphaBlend(
      appearance.accentColor.withValues(alpha: dark ? 0.17 : 0.22),
      context.colors.canvas,
    ),
    ink: context.colors.contentPrimary,
    shape: PaperSheetShape(corner: context.shapes.smallRadius),
    labelAt: const Offset(14, 20),
    labelSize: 14,
    mark: mark,
  );
}
