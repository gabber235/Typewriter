import "package:typewriter_panel/typewriter_panel.dart";

/// The face of the player [name], from the skin they wear in the game. Until
/// that is here it draws the outline of somebody.
///
/// Skins come from a public service, which so hears the name.
class PlayerHead extends HookWidget {
  const PlayerHead({required this.name, this.size = 32, this.xray, super.key});

  /// Null draws the outline of somebody.
  final String? name;
  final double size;

  /// Shows the skull below the face between two places, in widths of the head
  /// from its left side.
  final ValueListenable<(double, double)>? xray;

  /// The face with the hat over it, a pixel for each pixel of the skin.
  static ImageProvider _skinOf(String name) =>
      NetworkImage(Uri.https("mc-heads.net", "/avatar/$name/8").toString());

  @override
  Widget build(BuildContext context) {
    final skin = useMemoized(
      () => name == null || name!.isEmpty ? null : _skinOf(name!),
      [name],
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.2),
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _NobodyPainter(context.colors.contentSecondary),
              ),
              if (skin != null)
                Image(
                  image: skin,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.none,
                  frameBuilder: (context, face, frame, atOnce) => atOnce
                      ? face
                      : AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: const Duration(milliseconds: 180),
                          child: face,
                        ),
                  // Without a skin the outline stays.
                  errorBuilder: (context, _, _) => const SizedBox.shrink(),
                ),
              if (xray case final xray?)
                CustomPaint(
                  painter: _SkullPainter(
                    glow: context.colors.brand,
                    between: xray,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fills cells of the 8 by 8 pixels a face has in the game.
extension on Canvas {
  void fillCells(
    Size size,
    int column,
    int row,
    Color color, {
    int columns = 1,
    int rows = 1,
  }) {
    final cell = size.width / 8;
    drawRect(
      // Cells overlap a little, so no line shows between two of them.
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
}

class _NobodyPainter extends CustomPainter {
  const _NobodyPainter(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.fillCells(
      size,
      0,
      0,
      ink.withValues(alpha: 0.16),
      columns: 8,
      rows: 8,
    );
    for (final column in const [1, 5]) {
      canvas.fillCells(size, column, 4, ink.withValues(alpha: 0.4), columns: 2);
    }
  }

  @override
  bool shouldRepaint(_NobodyPainter old) => old.ink != ink;
}

class _SkullPainter extends CustomPainter {
  const _SkullPainter({required this.glow, required this.between})
    : super(repaint: between);

  final Color glow;
  final ValueListenable<(double, double)> between;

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
    final (from, to) = between.value;
    if (to <= 0 || from >= 1) return;
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(from * size.width, 0, to * size.width, size.height),
      )
      ..fillCells(size, 0, 0, const Color(0xFF04121F), columns: 8, rows: 8);
    final bone = Color.lerp(glow, const Color(0xFFFFFFFF), 0.72)!;
    for (final (row, line) in _skull.indexed) {
      for (var column = 0; column < 8; column++) {
        if (line[column] == "#") canvas.fillCells(size, column, row, bone);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SkullPainter old) =>
      old.glow != glow || old.between != between;
}
