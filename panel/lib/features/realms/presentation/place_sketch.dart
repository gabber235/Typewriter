import "package:typewriter_panel/typewriter_panel.dart";

/// A place from afar: what stands on it, where and in which colors. One that
/// has nothing on it shows [otherwise].
class PlaceSketch extends HookWidget {
  const PlaceSketch({
    required this.document,
    required this.place,
    required this.otherwise,
    super.key,
  });

  final AuthoringDocument document;
  final RealmPlace place;
  final Widget otherwise;

  @override
  Widget build(BuildContext context) {
    final sketch = useMemoized(
      () => SurfaceSketch.of(document, place.open, chosen: place.selected),
      [document, place],
    );
    return ExcludeSemantics(
      child: sketch == null
          ? Center(child: otherwise)
          : CustomPaint(
              size: Size.infinite,
              painter: _SketchPainter(
                sketch: sketch,
                plain: context.colors.contentSecondary,
                chosen: context.colors.focusRing,
              ),
            ),
    );
  }
}

class _SketchPainter extends CustomPainter {
  _SketchPainter({
    required this.sketch,
    required this.plain,
    required this.chosen,
  });

  final SurfaceSketch sketch;

  /// The color of what has none of its own.
  final Color plain;
  final Color chosen;

  /// Something small is not blown up to fill the room.
  static const _largestCell = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final area = (Offset.zero & size).deflate(3);
    if (area.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    switch (sketch) {
      case CanvasSketch(:final cards):
        _canvas(canvas, area, cards);
      case TimelineSketch(:final rows):
        _timeline(canvas, area, rows);
      case GridSketch(:final cards):
        _grid(canvas, area, cards);
      case LinesSketch(:final lines):
        _writing(canvas, area, lines);
    }
  }

  void _shape(Canvas canvas, Rect at, SketchMark mark, {double radius = 2}) {
    final shape = RRect.fromRectAndRadius(at, Radius.circular(radius));
    canvas.drawRRect(
      shape,
      Paint()
        ..color = (mark.color ?? plain).withValues(
          alpha: mark.chosen ? 1 : 0.65,
        ),
    );
    if (!mark.chosen) return;
    canvas.drawRRect(
      shape.inflate(2),
      Paint()
        ..color = chosen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _faint(Canvas canvas, Rect at, {double alpha = 0.12}) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(at, const Radius.circular(2)),
        Paint()..color = plain.withValues(alpha: alpha),
      );

  void _canvas(Canvas canvas, Rect area, List<SketchCard> cards) {
    final all = cards.map((it) => it.at).reduce((a, b) => a.expandToInclude(b));
    final scale = min(
      _largestCell,
      min(area.width / all.width, area.height / all.height),
    );
    final start = area.center - all.center * scale;
    for (final SketchCard(:at, :mark) in cards) {
      _shape(
        canvas,
        Rect.fromLTWH(
          start.dx + at.left * scale,
          start.dy + at.top * scale,
          max(3, at.width * scale - 1),
          max(3, at.height * scale - 1),
        ),
        mark,
      );
    }
  }

  void _timeline(Canvas canvas, Rect area, List<List<SketchBlock>> rows) {
    const between = 3.0;
    final shown = rows.take(6).toList();
    final height = min(
      13.0,
      (area.height - between * (shown.length - 1)) / shown.length,
    );
    final all = shown.length * (height + between) - between;
    final last = max(
      1,
      shown.expand((row) => row).map((it) => it.to).maxOrNull ?? 1,
    );
    final scale = area.width / last;
    var top = area.center.dy - all / 2;
    for (final row in shown) {
      _faint(canvas, Rect.fromLTWH(area.left, top, area.width, height));
      for (final SketchBlock(:from, :to, :mark) in row) {
        final left = area.left + from * scale;
        if (from == to) {
          final reach = height / 2 - 1;
          _shape(
            canvas,
            Rect.fromCircle(
              center: Offset(
                clampDouble(left, area.left + reach, area.right - reach),
                top + height / 2,
              ),
              radius: reach,
            ),
            mark,
            radius: reach,
          );
          continue;
        }
        _shape(
          canvas,
          Rect.fromLTWH(
            left,
            top + 1,
            max(3, (to - from) * scale - 1),
            height - 2,
          ),
          mark,
        );
      }
      top += height + between;
    }
  }

  void _grid(Canvas canvas, Rect area, List<SketchMark> cards) {
    const between = 5.0;
    const shape = 0.76;
    const most = 14;
    final shown = cards.take(most).toList();
    // One row while the cards stay large enough to tell apart.
    final rows = shown.length <= 5 ? 1 : 2;
    final columns = (shown.length / rows).ceil();
    final height = min(
      min(46.0, (area.height - between * (rows - 1)) / rows),
      (area.width - between * (columns - 1)) / columns / shape,
    );
    final card = Size(height * shape, height);
    final start =
        area.center -
        Offset(
          (columns * (card.width + between) - between) / 2,
          (rows * (card.height + between) - between) / 2,
        );
    for (final (index, mark) in shown.indexed) {
      _shape(
        canvas,
        start +
                Offset(
                  (index % columns) * (card.width + between),
                  (index ~/ columns) * (card.height + between),
                ) &
            card,
        mark,
        radius: 3,
      );
    }
  }

  void _writing(Canvas canvas, Rect area, List<SketchLine> lines) {
    const between = 4.0;
    const most = 9.0;
    final fits = max(1, ((area.height + between) / (4 + between)).floor());
    final shown = lines.take(fits).toList();
    final height = min(
      most,
      (area.height - between * (shown.length - 1)) / shown.length,
    );
    final form = shown.any((it) => it.value != null);
    final width = min(area.width, form ? 190.0 : 150.0);
    double lengthOf(SketchLine line) =>
        height + 5 + max(8, (width - line.depth * 10 - height - 5) * line.name);
    final widest = form
        ? width
        : shown.map((it) => it.depth * 10 + lengthOf(it)).max;
    final left = area.center.dx - widest / 2;
    final names = width * 0.32;
    var top =
        area.center.dy - (shown.length * (height + between) - between) / 2;
    for (final line in shown) {
      final SketchLine(:name, :value, :mark, :depth) = line;
      final into = form ? 0.0 : depth * 10.0;
      if (form) {
        if (name > 0) {
          _faint(
            canvas,
            Rect.fromLTWH(left, top + height / 4, names * name, height / 2),
            alpha: 0.5,
          );
        }
        final room = Rect.fromLTWH(
          left + names + 8,
          top,
          width - names - 8,
          height,
        );
        _faint(canvas, room);
        if (value != null) {
          _shape(
            canvas,
            Rect.fromLTWH(room.left, top, room.width * value, height),
            mark,
          );
        }
      } else {
        _shape(canvas, Rect.fromLTWH(left + into, top, height, height), mark);
        _faint(
          canvas,
          Rect.fromLTWH(
            left + into + height + 5,
            top + height / 4,
            lengthOf(line) - height - 5,
            height / 2,
          ),
          alpha: 0.5,
        );
      }
      top += height + between;
    }
  }

  @override
  bool shouldRepaint(_SketchPainter old) =>
      sketch != old.sketch || plain != old.plain || chosen != old.chosen;
}
