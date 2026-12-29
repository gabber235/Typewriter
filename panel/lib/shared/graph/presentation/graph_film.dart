import "package:typewriter_panel/typewriter_panel.dart";

/// How a graph looks while it shows a [GraphTrail]: as an X-ray film with a
/// light behind it, in a light panel as well as in a dark one.
///
/// Elements lose their own colors. What the trail did not reach is only a shade
/// on the film, and what it reached lets the light through, the last of it
/// most. It works on whatever an element paints, so nobody who writes one has
/// to do anything for it.
@immutable
final class GraphFilm {
  const GraphFilm._();

  static Color lightOf(GraphGlow glow) =>
      glow.broken ? FilmColors.broken : FilmColors.glow;

  /// The ground and the ink of an element.
  static (Color, Color) of(GraphGlow? glow) {
    const quiet = (FilmColors.shade, FilmColors.faint);
    if (glow == null) return quiet;
    final (ground, ink) = (
      Color.lerp(FilmColors.shade, FilmColors.tissue, 0.4 + 0.6 * glow.heat)!,
      Color.lerp(FilmColors.faint, FilmColors.bone, 0.6 + 0.4 * glow.heat)!,
    );
    return (
      Color.lerp(quiet.$1, ground, glow.shows)!,
      Color.lerp(quiet.$2, ink, glow.shows)!,
    );
  }

  /// Makes film of whatever is painted, for as far as [amount] goes. What is as
  /// deep as [card], the ground it is painted on, becomes [ground], and what is
  /// white [ink].
  static ColorFilter filter(
    Color ground,
    Color ink,
    double amount, {
    Color? card,
  }) {
    const weights = [0.35, 0.6, 0.05];
    final deep = card == null
        ? 0.375
        : min(
            weights[0] * card.r + weights[1] * card.g + weights[2] * card.b,
            0.9,
          );
    List<double> row(double low, double high) {
      final slope = (high - low) / (1 - deep);
      return [
        for (final weight in weights) weight * slope,
        0,
        (low - deep * slope) * 255,
      ];
    }

    final film = [
      ...row(ground.r, ink.r),
      ...row(ground.g, ink.g),
      ...row(ground.b, ink.b),
      ...const [0.0, 0.0, 0.0, 1.0, 0.0],
    ];
    return ColorFilter.matrix([
      for (final (index, value) in film.indexed)
        // Without any film every color is itself.
        lerpDouble(index % 6 == 0 ? 1 : 0, value, amount)!,
    ]);
  }
}
