import "package:typewriter_panel/typewriter_panel.dart";

/// The face of a player, drawn from their [name]: the same name always has the
/// same face. The real skin would have to come from another service, which then
/// hears who plays here.
class PlayerHead extends StatelessWidget {
  const PlayerHead({required this.name, this.size = 32, this.xray, super.key});

  /// Null draws the outline of somebody.
  final String? name;
  final double size;

  /// Shows the skull below the face between two places, in widths of the head
  /// from its left side.
  final ValueListenable<(double, double)>? xray;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.2),
      child: CustomPaint(
        size: Size.square(size),
        painter: _HeadPainter(
          face: name == null ? null : _Face.of(name!),
          nobody: context.colors.contentSecondary,
          glow: context.colors.brand,
          xray: xray,
        ),
      ),
    ),
  );
}

@immutable
class _Face {
  const _Face({
    required this.skin,
    required this.hair,
    required this.eyes,
    required this.style,
  });

  factory _Face.of(String name) {
    // Not the hash code, which another run or platform may count differently.
    final seed = name.codeUnits.fold(
      7,
      (seed, unit) => (seed * 31 + unit) & 0x3fffffff,
    );
    T pick<T>(List<T> from, int salt) => from[(seed ~/ salt) % from.length];
    return _Face(
      skin: pick(_skins, 1),
      hair: pick(_hairs, 7),
      eyes: pick(_eyes, 53),
      style: pick(_styles, 211),
    );
  }

  static const _skins = [
    Color(0xFFF2C9A5),
    Color(0xFFE3AC82),
    Color(0xFFC98B60),
    Color(0xFF9A6440),
    Color(0xFF6E4530),
  ];
  static const _hairs = [
    Color(0xFF3B2A20),
    Color(0xFF17171C),
    Color(0xFF8A4B22),
    Color(0xFFD9A441),
    Color(0xFFB23A2A),
    Color(0xFF5C6BC0),
    Color(0xFF2E9E83),
    Color(0xFFB9BCC6),
  ];
  static const _eyes = [
    Color(0xFF2F5FD0),
    Color(0xFF2E8B57),
    Color(0xFF5B3A1E),
    Color(0xFF7A3FC2),
  ];

  /// Where hair grows: `h` hair, `b` beard and `.` skin.
  static const _styles = [
    ["hhhhhhhh", "hhhhhhhh", "h......h", "........"],
    ["hhhhhhhh", "hhhhhhhh", "hhh...hh", "h......h"],
    ["hhhhhhhh", "hhhhhhhh", "hhhhhhhh", "h......h"],
    ["hhhhhhhh", "h......h", "........", "........"],
    ["hhhhhhhh", "hhhhhh.h", "hhh....h", "h......h"],
  ];

  final Color skin;
  final Color hair;
  final Color eyes;
  final List<String> style;
}

class _HeadPainter extends CustomPainter {
  _HeadPainter({
    required this.face,
    required this.nobody,
    required this.glow,
    required this.xray,
  }) : super(repaint: xray);

  final _Face? face;
  final Color nobody;
  final Color glow;
  final ValueListenable<(double, double)>? xray;

  static const _skull = [
    ".######.",
    "########",
    "########",
    "#  ##  #",
    "#  ##  #",
    "###  ###",
    ".######.",
    ".# ## #.",
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 8;
    void fill(
      int column,
      int row,
      Color color, {
      int columns = 1,
      int rows = 1,
    }) {
      canvas.drawRect(
        // A hair too large, so no line shows between two of them.
        Rect.fromLTWH(
          column * cell,
          row * cell,
          columns * cell + 0.4,
          rows * cell + 0.4,
        ),
        Paint()
          ..color = color
          ..isAntiAlias = false,
      );
    }

    final face = this.face;
    if (face == null) {
      fill(0, 0, nobody.withValues(alpha: 0.16), columns: 8, rows: 8);
      for (final column in const [1, 5]) {
        fill(column, 4, nobody.withValues(alpha: 0.4), columns: 2);
      }
      return;
    }
    fill(0, 0, face.skin, columns: 8, rows: 8);
    for (final (row, line) in face.style.indexed) {
      for (var column = 0; column < 8; column++) {
        if (line[column] == "h") fill(column, row, face.hair);
      }
    }
    fill(1, 4, const Color(0xFFFFFFFF));
    fill(6, 4, const Color(0xFFFFFFFF));
    fill(2, 4, face.eyes);
    fill(5, 4, face.eyes);
    final shade = Color.alphaBlend(const Color(0x33000000), face.skin);
    fill(3, 5, shade, columns: 2);
    fill(
      2,
      6,
      Color.alphaBlend(const Color(0x55401010), face.skin),
      columns: 4,
    );

    final band = xray?.value;
    if (band == null || band.$2 <= 0 || band.$1 >= 1) return;
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(
          band.$1 * size.width,
          0,
          band.$2 * size.width,
          size.height,
        ),
      );
    fill(0, 0, const Color(0xFF04121F), columns: 8, rows: 8);
    final bone = Color.lerp(glow, const Color(0xFFFFFFFF), 0.72)!;
    for (final (row, line) in _skull.indexed) {
      for (var column = 0; column < 8; column++) {
        if (line[column] == "#") fill(column, row, bone);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeadPainter old) =>
      old.face != face ||
      old.nobody != nobody ||
      old.glow != glow ||
      old.xray != xray;
}
