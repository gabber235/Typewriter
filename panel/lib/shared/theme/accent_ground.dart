import "package:typewriter_panel/typewriter_panel.dart";

/// The colors of something that stands in the color of its kind, such as a card
/// on a canvas: all of it in that accent, as deep as white on it needs.
@immutable
final class AccentGround {
  AccentGround.of(BuildContext context, Color accent)
    : ground = accent.behindWhite(
        dark: Theme.brightnessOf(context) == Brightness.dark,
      );

  final Color ground;

  Color get content => Colors.white;
  Color get contentSecondary => Colors.white.withValues(alpha: 0.9);

  /// What calls for a look at it, on [sign].
  static const danger = Color(0xffc62828);
  static const warning = Color(0xffb26a00);

  /// The ground of a sign on any card.
  static const sign = Color(0xffffffff);

  /// The large icon in its corner. It is darker than the ground, so words over
  /// it read as well as beside it.
  Color get ghost => Colors.black.withValues(alpha: 0.13);
}

extension CardColor on Color {
  /// This color, as deep as it has to be for white text on it.
  Color behindWhite({required bool dark}) {
    const contrast = 5.4;
    var deep = HSLColor.fromColor(withValues(alpha: 1));
    deep = deep
        .withLightness(clampDouble(deep.lightness, 0.28, 0.5))
        .withSaturation(deep.saturation * (dark ? 0.85 : 0.9));
    while (1.05 / (deep.toColor().computeLuminance() + 0.05) < contrast &&
        deep.lightness > 0.05) {
      deep = deep.withLightness(deep.lightness - 0.01);
    }
    return deep.toColor();
  }
}
