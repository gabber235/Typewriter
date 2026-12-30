import "package:typewriter_panel/typewriter_panel.dart";

/// Fills [area] with the pattern that shows how see through a color is.
void paintCheckers(Canvas canvas, Rect area, {double cell = 5}) {
  canvas.drawRect(area, Paint()..color = const Color(0xFFF1F1F1));
  final dark = Paint()..color = const Color(0xFFBDBDBD);
  for (var row = 0; row * cell < area.height; row++) {
    for (
      var column = row.isEven ? 1 : 0;
      column * cell < area.width;
      column += 2
    ) {
      canvas.drawRect(
        Rect.fromLTWH(
          area.left + column * cell,
          area.top + row * cell,
          cell,
          cell,
        ).intersect(area),
        dark,
      );
    }
  }
}
