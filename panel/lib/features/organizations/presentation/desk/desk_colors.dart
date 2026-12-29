part of "desk.dart";

/// The colors of what lies on the desk. They belong to its drawing, which is
/// the same in light and dark.
abstract final class _DeskColors {
  static const paper = Color(0xFFF7F4EA);
  static const paperBelow = Color(0xFFEFE8D4);
  static const paperLowest = Color(0xFFE6DCC2);
  static const ink = Color(0xFF26304A);
  static const inkSoft = Color(0xFF4C556B);

  static const amber = Color(0xFFFFB340);
  static const amberDeep = Color(0xFFD9811A);
  static const navy = Color(0xFF0B1F44);
  static const onBlue = Color(0xFFFFFFFF);

  /// The painted metal of the typewriter.
  static const machine = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF2F9DF2), Color(0xFF1272D3), Color(0xFF0A4FA8)],
    stops: [0, 0.35, 1],
  );
  static const steel = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF7487AE), Color(0xFF3F4F75)],
  );
  static const wire = LinearGradient(
    colors: [Color(0xFFDFE7F5), Color(0xFF8796B8)],
  );

  static const stamp = Color(0xFF4FB2FF);
  static const seal = Color(0xF20E1B33);

  static const lit = [Color(0xFFE2FFEC), Color(0xFF4ADE80), Color(0xFF15803D)];
  static const glow = Color(0x734ADE80);
  static const dark = [Color(0xFF3A4A6B), Color(0xFF26375A), Color(0xFF1B2947)];

  static const books = [
    Color(0xFFFF6B3D),
    Color(0xFF8B5CF6),
    Color(0xFF0EA5A4),
    Color(0xFFF59E0B),
    Color(0xFF3B82F6),
    Color(0xFFEC4899),
    Color(0xFF22C55E),
    Color(0xFFEF4444),
    Color(0xFF6366F1),
    Color(0xFF14B8A6),
  ];
  static const light = Color(0xFFFFFFFF);
  static const shade = Color(0xFF000000);
  static const band = Color(0x8AFFFFFF);

  static const lift = [
    BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 6)),
  ];
}
