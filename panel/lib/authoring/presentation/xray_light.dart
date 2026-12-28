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
  Duration get takes => Duration(milliseconds: on ? 1000 : 680);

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
    for (final (name, value) in [
      ("uCorner", corner),
      // On its way back the first of it would only pass outside of the panel.
      ("uWay", on ? way : (1 - way) * 0.92),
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
