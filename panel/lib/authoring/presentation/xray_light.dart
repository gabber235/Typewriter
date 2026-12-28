import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// The light of the X-ray over the whole panel. Turned [on], it leaves the card
/// and shows the page as an X-ray while it passes. Turned off, it falls
/// together and drains back into the card.
class XRayLight extends PanelEffect {
  const XRayLight({
    required this.on,
    required this.glow,
    required this.brightness,
    required this.corner,
  });

  final bool on;
  final Color glow;
  final Brightness brightness;

  /// The radius of the corners of the card.
  final double corner;

  static ui.FragmentProgram? _program;

  /// Gets the light ready. Until then it paints nothing.
  static Future<void> load() async =>
      _program ??= await ui.FragmentProgram.fromAsset("shaders/x_ray.frag");

  @override
  Duration get takes => Duration(milliseconds: on ? 700 : 460);

  @override
  void paint(Canvas canvas, Size size, Rect from, double way) {
    final program = _program;
    if (program == null || way <= 0 || way >= 1) return;
    final dark = brightness == Brightness.dark;
    final layers = [
      if (dark) BlendMode.colorDodge else BlendMode.difference,
      BlendMode.color,
      BlendMode.srcOver,
    ];
    for (final (layer, blend) in layers.indexed) {
      final shader = program.fragmentShader();
      shader.getUniformVec2("uSize").set(size.width, size.height);
      shader
          .getUniformVec4("uCard")
          .set(from.left, from.top, from.right, from.bottom);
      shader.getUniformVec3("uGlow").set(glow.r, glow.g, glow.b);
      for (final (name, value) in [
        ("uCorner", corner),
        ("uWay", way),
        ("uOn", on ? 1.0 : 0.0),
        ("uDark", dark ? 1.0 : 0.0),
        ("uLayer", layer.toDouble()),
      ]) {
        shader.getUniformFloat(name).set(value);
      }
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = shader
          ..blendMode = blend,
      );
      shader.dispose();
    }
  }

  @override
  bool operator ==(Object other) => other is XRayLight && other.on == on;

  @override
  int get hashCode => on.hashCode;
}
