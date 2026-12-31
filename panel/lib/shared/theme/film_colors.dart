import "dart:ui";

/// The colors of an X-ray film with a light behind it. They are the same in a
/// light and in a dark panel, as the film is dark in both.
abstract final class FilmColors {
  /// The film where nothing is.
  static const plate = Color(0xff040b16);

  /// Before the lamp, and an element that the trail did not reach.
  static const shade = Color(0xff0b1a2d);

  /// What tells about it, over the film.
  static const card = Color(0xff11283f);

  /// Below what floats over the film.
  static const shadow = Color(0x40000000);

  /// What stands on such an element.
  static const faint = Color(0xff48637f);

  /// What a person wrote on the graph for who reads it. No trail comes there,
  /// so it is less clear than what lights up, and still read.
  static const words = Color(0xff8aa5bf);

  /// An element that the trail reached, and what stands on it.
  static const tissue = Color(0xff14406b);

  /// An element that the lamp shines through for as long as something lasts.
  static const lit = Color(0xff1d62a3);
  static const bone = Color(0xffeaf7ff);

  /// The light, and the light of what went wrong.
  static const glow = Color(0xff57b6ff);
  static const broken = Color(0xffff5a52);

  /// Words about that, which are read on the film.
  static const brokenWords = Color(0xffffa39e);
}
