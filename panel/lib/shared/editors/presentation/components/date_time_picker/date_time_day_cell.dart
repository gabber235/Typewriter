import "package:typewriter_panel/typewriter_panel.dart";

/// One day, month or year a person can pick in the calendar.
///
/// The calendar around it owns the keyboard. It says through [focused] whether
/// the keyboard is on this cell.
class CalendarCell extends StatelessWidget {
  const CalendarCell({
    required this.label,
    required this.selected,
    required this.focused,
    required this.onPressed,
    this.semanticLabel,
    this.quiet = false,
    this.today = false,
    this.height = 34,
    super.key,
  });

  final String label;
  final String? semanticLabel;
  final bool selected;
  final bool focused;

  /// Whether it stands back, such as a day of the month before.
  final bool quiet;

  /// Marks the present day.
  final bool today;
  final double height;

  /// Picks it, or null when it cannot be picked.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ink = selected
        ? colors.onBrand
        : quiet
        ? colors.contentSecondary.withValues(alpha: 0.6)
        : colors.contentPrimary;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onPressed != null,
      label: semanticLabel ?? label,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: ControlDetector(
          highlighted: focused,
          onPressed: onPressed,
          builder: (context, touch) => CustomPaint(
            painter: _CellPainter(
              touch: touch,
              fill: selected
                  ? colors.brand
                  : colors.contentPrimary.withValues(
                      alpha: 0.1 * clampDouble(touch.reach, 0, 1),
                    ),
              raised: selected,
              ring: colors.focusRing,
              today: today ? (selected ? colors.onBrand : colors.brand) : null,
            ),
            child: Transform.translate(
              offset: Offset(
                0,
                selected ? -1.5 * touch.popped + touch.press : touch.press,
              ),
              child: SizedBox(
                height: height,
                child: Center(
                  child: Text(
                    label,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _CellPainter extends CustomPainter {
  const _CellPainter({
    required this.touch,
    required this.fill,
    required this.raised,
    required this.ring,
    required this.today,
  });

  final ControlTouch touch;
  final Color fill;
  final bool raised;
  final Color ring;
  final Color? today;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(1.5),
      const Radius.circular(8),
    );
    if (raised) {
      paintPiece(
        canvas,
        shape,
        color: fill,
        popped: touch.popped,
        pressed: touch.press,
      );
    } else if (fill.a > 0) {
      canvas.drawRRect(shape, Paint()..color = fill);
    }
    if (today case final today?) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height - 6),
        1.75,
        Paint()..color = today,
      );
    }
    if (touch.ring) paintRing(canvas, shape, ring);
  }

  @override
  bool shouldRepaint(_CellPainter old) => true;
}
