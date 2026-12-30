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
    this.typed,
    super.key,
  });

  static const double height = 34;

  final String label;
  final String? semanticLabel;
  final bool selected;
  final bool focused;

  /// Whether it stands back, such as a day of the month before.
  final bool quiet;

  /// Marks the present day.
  final bool today;

  /// How many of its first letters a person typed. Zero when they typed
  /// something else, and null when they are not typing.
  final int? typed;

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
    final typed = this.typed ?? 0;
    final faded = this.typed == 0;
    final marked = selected
        ? colors.onBrand
        : colors.brand.readableOn(colors.surfaceRaised);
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
            // The label keeps still. Text that moves less than a pixel jitters.
            child: SizedBox(
              height: height,
              child: Center(
                child: AnimatedDefaultTextStyle(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(
                    color: faded || typed > 0
                        ? ink.withValues(alpha: ink.a * (faded ? 0.3 : 0.65))
                        : ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: label.substring(0, typed),
                          style: DefaultTextStyle.of(context).style
                              .copyWith(color: marked),
                        ),
                        TextSpan(text: label.substring(typed)),
                      ],
                    ),
                    maxLines: 1,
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
