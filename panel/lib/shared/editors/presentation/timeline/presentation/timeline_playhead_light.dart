import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// Tells the timeline in [child] where it plays for the player that a person
/// follows, if it does.
class TimelinePlays extends InheritedWidget {
  const TimelinePlays({
    required this.playhead,
    required super.child,
    super.key,
  });

  final TimelinePlayhead? playhead;

  static TimelinePlayhead? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TimelinePlays>()?.playhead;

  @override
  bool updateShouldNotify(TimelinePlays oldWidget) =>
      playhead != oldWidget.playhead;
}

/// Shows over a timeline where it plays for somebody: a line through all
/// tracks with who it is for, and the blocks it is in lit for as long as it is
/// in them. The line moves because time does; the light of a block does not.
///
/// It paints on a layer of its own, so the timeline is not painted again.
class TimelinePlayheadLight extends HookWidget {
  const TimelinePlayheadLight({
    required this.playhead,
    required this.viewport,
    required this.placement,
    required this.rulerHeight,
    super.key,
  });

  final TimelinePlayhead playhead;
  final TimelineViewport viewport;
  final TimelinePlacementResult placement;
  final double rulerHeight;

  /// How often it moves for who wants less motion.
  static const _seldom = Duration(seconds: 1);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final provider = useSingleTickerProvider();
    final now = useValueNotifier(clock.now());
    useEffect(() {
      now.value = clock.now();
      if (!playhead.plays) return null;
      if (still) {
        return Timer.periodic(_seldom, (_) => now.value = clock.now()).cancel;
      }
      final ticker = provider.createTicker((_) => now.value = clock.now());
      unawaited(ticker.start());
      return ticker.dispose;
    }, [playhead, still]);
    return Semantics(
      container: true,
      label: playhead.plays
          ? "Plays for ${playhead.player} now"
          : "Waits for ${playhead.player} at frame ${playhead.frame}",
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _PlayheadPainter(
              playhead: playhead,
              now: now,
              viewport: viewport,
              placement: placement,
              rulerHeight: rulerHeight,
              light: context.colors.brand,
              onLight: context.colors.onBrand,
              words: context.theme.textTheme.labelMedium!.strong,
              corner: context.shapes.medium,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayheadPainter extends CustomPainter {
  _PlayheadPainter({
    required this.playhead,
    required this.now,
    required this.viewport,
    required this.placement,
    required this.rulerHeight,
    required this.light,
    required this.onLight,
    required this.words,
    required this.corner,
  }) : super(repaint: now);

  final TimelinePlayhead playhead;
  final ValueListenable<DateTime> now;
  final TimelineViewport viewport;
  final TimelinePlacementResult placement;
  final double rulerHeight;
  final Color light;
  final Color onLight;
  final TextStyle words;
  final double corner;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = playhead.at(now.value);
    final along = viewport.frameToPixel(frame);
    final x = along - viewport.horizontalOffset;
    canvas
      ..save()
      ..clipRect(Offset(0, rulerHeight) & size);
    for (final placed in placement.visibleElements) {
      if (along < placed.rect.left || along >= placed.rect.right) continue;
      _paintLit(
        canvas,
        placed.rect.shift(
          Offset(
            -viewport.horizontalOffset,
            rulerHeight - viewport.verticalOffset,
          ),
        ),
      );
    }
    canvas.restore();
    if (x < -1 || x > size.width + 1) return;
    canvas.drawLine(
      Offset(x, _nameTop + 6),
      Offset(x, size.height),
      Paint()
        ..color = light
        ..strokeWidth = 2,
    );
    _paintName(canvas, size, x);
  }

  void _paintLit(Canvas canvas, Rect rect) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(corner));
    canvas
      ..drawDRRect(
        shape.inflate(9),
        shape,
        Paint()
          ..color = light.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawRRect(
        shape.deflate(1.25),
        Paint()
          ..color = light
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
  }

  /// Where the name is over the numbers of the ruler, and not half on them.
  static const _nameTop = 5.0;

  void _paintName(Canvas canvas, Size size, double x) {
    final name = TextPainter(
      text: TextSpan(
        text: playhead.player,
        style: words.copyWith(color: onLight),
      ),
      textDirection: ui.TextDirection.ltr,
      maxLines: 1,
      ellipsis: "…",
    )..layout(maxWidth: 120);
    const sign = 9.0;
    final wide = name.width + sign + 18;
    final tag = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        clampDouble(x - wide / 2, 2, max(2, size.width - wide - 2)),
        _nameTop,
        wide,
        name.height + 6,
      ),
      const Radius.circular(8),
    );
    final at = Offset(tag.left + 7, tag.center.dy);
    final ink = Paint()..color = onLight;
    canvas.drawRRect(tag, Paint()..color = light);
    // The signs of a player: it plays, or it waits.
    if (playhead.plays) {
      canvas.drawPath(
        Path()..addPolygon([
          at + const Offset(0, -4.5),
          at + const Offset(sign - 1, 0),
          at + const Offset(0, 4.5),
        ], true),
        ink,
      );
    } else {
      for (final left in const [0.0, 5.0]) {
        canvas.drawRect(at + Offset(left, -4.5) & const Size(3, 9), ink);
      }
    }
    name.paint(
      canvas,
      Offset(at.dx + sign + 4, tag.center.dy - name.height / 2),
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_PlayheadPainter old) =>
      old.playhead != playhead ||
      old.viewport != viewport ||
      !identical(old.placement, placement) ||
      old.light != light ||
      old.words != words;
}
