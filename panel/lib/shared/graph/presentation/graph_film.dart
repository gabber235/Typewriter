import "package:typewriter_panel/typewriter_panel.dart";

/// How a graph looks while it shows a [GraphTrail]: as an X-ray film with a
/// light behind it, in a light panel as well as in a dark one.
///
/// Elements lose their own colors. What the trail did not reach is only a shade
/// on the film, and what it reached lets the light through, what is so now
/// most. It works on whatever an element paints, so nobody who writes one has
/// to do anything for it.
@immutable
final class GraphFilm {
  const GraphFilm._();

  static Color lightOf(GraphGlow glow) =>
      glow.broken ? FilmColors.broken : FilmColors.glow;

  /// The ground and the ink of an element. What is so now lets the light
  /// through, and what only happened does so a little.
  static (Color, Color) of(GraphGlow? glow, {bool written = false}) {
    if (written) return (FilmColors.shade, FilmColors.words);
    if (glow == null) return (FilmColors.shade, FilmColors.faint);
    final there = glow.fresh == 0 ? 0.0 : 0.6 + 0.4 * glow.fresh;
    return (
      Color.lerp(
        Color.lerp(FilmColors.shade, FilmColors.tissue, there * 0.6),
        FilmColors.lit,
        glow.steady,
      )!,
      Color.lerp(FilmColors.faint, FilmColors.bone, max(there, glow.steady))!,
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
    final deep = card == null ? 0.375 : min(_depthOf(card), 0.9);
    return _between((deep, ground), (1, ink), amount);
  }

  /// Makes film of a sheet or an area with words on it, for as far as [amount]
  /// goes. Its own [ground] and [ink] can be light on dark or dark on light.
  static ColorFilter words(Color ground, Color ink, double amount) {
    final (low, high) = of(null, written: true);
    final from = _depthOf(ground);
    final to = _depthOf(ink);
    // A wash becomes one of ink. It lets most of the film through, so words
    // are read on it, also those that were as deep as the wash.
    return ground.a < 0.5
        ? _between((0, high), (1, high), amount)
        : _between((from, low), (to, high), amount);
  }

  static const _weights = [0.35, 0.6, 0.05];

  static double _depthOf(Color color) =>
      _weights[0] * color.r + _weights[1] * color.g + _weights[2] * color.b;

  /// Gives what is as deep as one of the two the color of it, and all else a
  /// color on the line through both.
  static ColorFilter _between(
    (double, Color) from,
    (double, Color) to,
    double amount,
  ) {
    final (deep, ground) = from;
    final (light, ink) = to;
    List<double> row(double low, double high) {
      final slope = (high - low) / (light - deep);
      return [
        for (final weight in _weights) weight * slope,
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
