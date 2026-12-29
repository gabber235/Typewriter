import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// The wave of the X-ray over the whole panel. Turned [on], it leaves the card
/// and shows what it passes as an X-ray. Turned off, it comes back from the
/// edges of the panel into the card.
class XRayLight extends PanelEffect {
  const XRayLight({
    required this.on,
    required this.glow,
    required this.ground,
    required this.brightness,
    required this.corner,
  });

  final bool on;
  final Color glow;

  /// What the page stands on. All that looks different is in the way of the
  /// rays.
  final Color ground;
  final Brightness brightness;

  /// The radius of the corners of the card.
  final double corner;

  static ui.FragmentProgram? _program;

  /// Gets the light ready. Until then it paints nothing.
  static Future<void> load() async =>
      _program ??= await ui.FragmentProgram.fromAsset("shaders/x_ray.frag");

  @override
  Duration get takes => Duration(milliseconds: on ? 2500 : 480);

  /// Where the wave is at [way]. On its way out it gathers in the card, leaves
  /// it slowly, rushes over the page and slows down at the far corner. On its
  /// way back it only gets faster, as if the card draws it in.
  ({double front, double back, double shows, double spark, double pull}) _at(
    double way,
  ) {
    double part(double from, double to, [double? at]) =>
        clampDouble(((at ?? way) - from) / (to - from), 0, 1);
    double smooth(double x) => x * x * (3 - 2 * x);

    if (on) {
      return (
        front: smooth(part(0.08, 0.74)),
        back: smooth(part(0.36, 1)),
        shows: smooth(part(0.08, 0.14)),
        spark: 1 - smooth(part(0.72, 0.95)),
        pull: smooth(part(0, 0.1)) * (1 - smooth(part(0.1, 0.26))),
      );
    }
    // The first of it would only pass outside of the panel.
    final left = (1 - way) * 0.92;
    return (
      front: 1 - pow(1 - part(0, 0.8, left), 1.7).toDouble(),
      back: smooth(part(0.2, 1, left)),
      shows: smooth(part(0, 0.07, left)),
      spark: 1 - smooth(part(0.82, 1, left)),
      pull: 0,
    );
  }

  @override
  void paint(Canvas canvas, Size size, ui.Image page, Rect from, double way) {
    final shader = _program?.fragmentShader();
    if (shader == null) return;
    shader.getUniformVec2("uSize").set(size.width, size.height);
    shader
        .getUniformVec4("uCard")
        .set(from.left, from.top, from.right, from.bottom);
    shader.getUniformVec3("uGlow").set(glow.r, glow.g, glow.b);
    shader.getUniformVec3("uGround").set(ground.r, ground.g, ground.b);
    const film = FilmColors.shade;
    shader.getUniformVec3("uFilm").set(film.r, film.g, film.b);
    final at = _at(way);
    for (final (name, value) in [
      ("uCorner", corner),
      ("uFront", at.front),
      ("uBack", at.back),
      ("uShows", at.shows),
      ("uSpark", at.spark),
      ("uPull", at.pull),
      ("uTime", way * takes.inMilliseconds / 1000),
      ("uDark", brightness == Brightness.dark ? 1.0 : 0.0),
    ]) {
      shader.getUniformFloat(name).set(value);
    }
    shader.setImageSampler(0, page);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    shader.dispose();
  }

  @override
  bool operator ==(Object other) => other is XRayLight && other.on == on;

  @override
  int get hashCode => on.hashCode;
}
