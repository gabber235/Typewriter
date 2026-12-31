import "package:typewriter_panel/typewriter_panel.dart";

/// Paints frame ticks and labels using the same viewport coordinates as the plane.
class TimelineRuler extends StatelessWidget {
  const TimelineRuler({
    required this.viewport,
    required this.style,
    this.span,
    this.guides = const {},
    this.labelOf,
    super.key,
  });

  final TimelineViewport viewport;
  final TimelineStyle style;

  /// What stands beside the line of a frame, or null for the number of it.
  final String? Function(int frame)? labelOf;

  /// The part to stand out, such as that of the element a person points at or
  /// holds.
  final TimelineSpan? span;

  /// The frames that are marked across all tracks, with how strongly.
  final Map<TimelineGuide, double> guides;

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
          guides: guides,
          labelOf: labelOf,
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
    required this.guides,
    required this.labelOf,
    required this.accent,
    required this.onAccent,
  });

  final TimelineViewport viewport;
  final TimelineStyle style;
  final TextStyle? textStyle;
  final TimelineSpan? span;
  final Map<TimelineGuide, double> guides;
  final String? Function(int frame)? labelOf;
  final Color accent;
  final Color onAccent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final background = Paint()..color = style.palette.rulerBackground;
    canvas.drawRect(Offset.zero & size, background);

    final divider = Paint()
      ..color = style.palette.headerDivider
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      divider,
    );

    final line = Paint();
    final ticks = style
        .gridAt(viewport.pixelsPerFrame)
        .between(viewport.visibleStartFrame, viewport.visibleEndFrame);
    for (final tick in ticks) {
      final x = viewport.frameToPixel(tick.frame) - viewport.horizontalOffset;
      canvas.drawLine(
        Offset(x, size.height - 6 - 8 * tick.large),
        Offset(x, size.height),
        line
          ..color = style.palette.lineOf(tick)
          ..strokeWidth = 1 + 0.2 * tick.large,
      );
      if (tick.large == 0) continue;
      final label = labelOf == null ? "${tick.frame}" : labelOf!(tick.frame);
      if (label == null) continue;
      TextPainter(
          text: TextSpan(
            text: label,
            style: textStyle?.copyWith(
              color: style.palette.textMuted.withValues(
                // A number is soon readable or not there.
                alpha: style.palette.textMuted.a * min(1, tick.large * 2.5),
              ),
            ),
          ),
          textDirection: TextDirection.ltr,
        )
        ..layout()
        ..paint(canvas, Offset(x + 6, 8));
    }
    for (final MapEntry(key: guide, value: shown) in guides.entries) {
      final x =
          (guide.moment
              ? viewport.frameCenterToPixel(guide.frame)
              : viewport.frameToPixel(guide.frame)) -
          viewport.horizontalOffset;
      canvas.drawLine(
        Offset(x, size.height - 14),
        Offset(x, size.height),
        Paint()
          ..color = accent.withValues(alpha: 0.9 * shown)
          ..strokeWidth = 1.5,
      );
    }
    if (span case final span?) _paintSpan(canvas, size, span);
  }

  /// The part of the ruler above [span], with its first and last frame.
  void _paintSpan(Canvas canvas, Size size, TimelineSpan span) {
    final left = viewport.frameToPixel(span.start) - viewport.horizontalOffset;
    final right = viewport.frameToPixel(span.end) - viewport.horizontalOffset;
    final fill = Paint()..color = accent.withValues(alpha: span.shown);
    canvas.drawRect(
      Rect.fromLTRB(left, size.height - 4, max(right, left + 2), size.height),
      fill,
    );
    TextPainter words(int frame) => TextPainter(
      text: TextSpan(
        text: "$frame",
        style: textStyle?.copyWith(
          color: onAccent.withValues(alpha: span.shown),
          fontFeatures: const [.tabularFigures()],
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
        fill,
      );
      words.paint(canvas, area.topLeft + const Offset(5, 2));
    }

    final start = words(span.first);
    if (span.first == span.last) {
      tag(start, (left + right - start.width - 10) / 2);
      return;
    }
    // The two never cover each other: a short span has them on both sides, and
    // they slide in as it gets longer.
    final end = words(span.last);
    final room = right - left - start.width - end.width - 24;
    final within = Curves.easeInOut.transform((room / 32).clamp(0, 1));
    tag(start, left - (start.width + 12) * (1 - within));
    tag(end, right + 2 - (end.width + 12) * within);
  }

  @override
  bool shouldRepaint(covariant _TimelineRulerPainter oldDelegate) {
    return oldDelegate.viewport != viewport ||
        oldDelegate.style != style ||
        oldDelegate.span != span ||
        oldDelegate.labelOf != labelOf ||
        !mapEquals(oldDelegate.guides, guides) ||
        oldDelegate.accent != accent;
  }
}
