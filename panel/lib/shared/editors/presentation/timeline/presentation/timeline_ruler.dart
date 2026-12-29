import "package:typewriter_panel/typewriter_panel.dart";

/// Paints frame ticks and labels using the same viewport coordinates as the plane.
class TimelineRuler extends StatelessWidget {
  const TimelineRuler({
    required this.viewport,
    required this.style,
    this.span,
    super.key,
  });

  final TimelineViewport viewport;
  final TimelineStyle style;

  /// The first and the last frame to stand out, such as those of the element a
  /// person points at or holds.
  final (int, int)? span;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: style.rulerHeight,
      child: CustomPaint(
        painter: _TimelineRulerPainter(
          viewport: viewport,
          style: style,
          textStyle: Theme.of(context).textTheme.labelSmall,
          span: span,
          accent: context.colors.selection,
          onAccent: context.colors.onBrand,
        ),
      ),
    );
  }
}

class _TimelineRulerPainter extends CustomPainter {
  const _TimelineRulerPainter({
    required this.viewport,
    required this.style,
    required this.textStyle,
    required this.span,
    required this.accent,
    required this.onAccent,
  });

  final TimelineViewport viewport;
  final TimelineStyle style;
  final TextStyle? textStyle;
  final (int, int)? span;
  final Color accent;
  final Color onAccent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final background = Paint()..color = style.palette.rulerBackground;
    canvas.drawRect(Offset.zero & size, background);

    final minorStep = _tickStep(
      viewport.pixelsPerFrame,
      style.gridMinorMinSpacing,
    );
    final majorStep = _tickStep(
      viewport.pixelsPerFrame,
      style.gridMajorMinSpacing,
    );
    final startFrame = (viewport.visibleStartFrame ~/ minorStep) * minorStep;

    final divider = Paint()
      ..color = style.palette.headerDivider
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      divider,
    );

    for (
      var frame = startFrame;
      frame <= viewport.visibleEndFrame + majorStep;
      frame += minorStep
    ) {
      final x = viewport.frameToPixel(frame) - viewport.horizontalOffset;
      final isMajor = frame % majorStep == 0;
      final linePaint = Paint()
        ..color = isMajor ? style.palette.gridMajor : style.palette.gridMinor
        ..strokeWidth = isMajor ? 1.2 : 1;
      final top = size.height - (isMajor ? 14 : 7);
      canvas.drawLine(Offset(x, top), Offset(x, size.height), linePaint);

      if (!isMajor) continue;
      TextPainter(
          text: TextSpan(
            text: "$frame",
            style: textStyle?.copyWith(color: style.palette.textMuted),
          ),
          textDirection: TextDirection.ltr,
        )
        ..layout()
        ..paint(canvas, Offset(x + 6, 8));
    }
    if (span case final span?) _paintSpan(canvas, size, span);
  }

  /// The part of the ruler above [span], with its first and last frame.
  void _paintSpan(Canvas canvas, Size size, (int, int) span) {
    final (first, last) = span;
    final left = viewport.frameToPixel(first) - viewport.horizontalOffset;
    final right = viewport.frameToPixel(last + 1) - viewport.horizontalOffset;
    canvas.drawRect(
      Rect.fromLTRB(left, size.height - 4, max(right, left + 2), size.height),
      Paint()..color = accent,
    );
    TextPainter words(int frame) => TextPainter(
      text: TextSpan(
        text: "$frame",
        style: textStyle?.copyWith(
          color: onAccent,
          fontVariations: const [.weight(700)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    void tag(TextPainter words, double at) {
      final area = Rect.fromLTWH(
        at,
        size.height - words.height - 12,
        words.width + 10,
        words.height + 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(area, const Radius.circular(6)),
        Paint()..color = accent,
      );
      words.paint(canvas, area.topLeft + const Offset(5, 2));
    }

    final start = words(first);
    if (first == last) {
      tag(start, (left + right - start.width - 10) / 2);
      return;
    }
    // The two never cover each other: a short span has them on both sides.
    final end = words(last);
    final wide = right - left >= start.width + end.width + 24;
    tag(start, wide ? left : left - start.width - 12);
    tag(end, wide ? right - end.width - 10 : right + 2);
  }

  int _tickStep(double pixelsPerFrame, double minSpacing) {
    for (final step in style.gridTickSteps) {
      if (step * pixelsPerFrame >= minSpacing) {
        return step;
      }
    }
    return style.gridTickSteps.last;
  }

  @override
  bool shouldRepaint(covariant _TimelineRulerPainter oldDelegate) {
    return oldDelegate.viewport != viewport ||
        oldDelegate.style != style ||
        oldDelegate.span != span ||
        oldDelegate.accent != accent;
  }
}
