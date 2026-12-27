import "package:typewriter_panel/typewriter_panel.dart";

/// Turns one of several small things on or off where all of them stay in view.
///
/// Use it for a handful of short names, such as roles or suggested values. A
/// longer list belongs in a [MultiDropdown].
class ToggleChip extends StatelessWidget {
  const ToggleChip({
    required this.label,
    required this.selected,
    required this.onChanged,
    this.icon,
    this.color,
    this.labelStyle,
    this.padding,
    this.focusNode,
    this.tooltip,
    super.key,
  });

  final String label;
  final bool selected;

  /// Receives the new state, or null while it cannot be changed.
  final ValueChanged<bool>? onChanged;
  final Widget? icon;

  /// The color it takes on while selected, instead of the panel's own.
  final Color? color;
  final TextStyle? labelStyle;
  final EdgeInsetsGeometry? padding;
  final FocusNode? focusNode;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final surface = Surface.colorOf(context);
    final own = color ?? colors.brand;
    final fill = selected
        ? Color.alphaBlend(own.withValues(alpha: 0.26), surface)
        : Color.alphaBlend(
            colors.contentPrimary.withValues(alpha: 0.08),
            surface,
          );
    final ink = selected
        ? own.readableOn(fill, contrast: identityTextContrast)
        : colors.contentPrimary.withValues(alpha: 0.82);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged!(!selected),
        child: ControlDetector(
          focusNode: focusNode,
          tooltip: tooltip,
          onPressed: onChanged == null ? null : () => onChanged!(!selected),
          builder: (context, touch) => CustomPaint(
            painter: _ToggleChipPainter(
              fill: fill,
              touch: touch,
              ring: colors.focusRing,
            ),
            child: Transform.translate(
              offset: Offset(0, -1.5 * touch.popped + touch.press),
              child: Padding(
                padding:
                    padding ??
                    EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: context.spacing.space1,
                    ),
                child: IconTheme.merge(
                  data: IconThemeData(size: 14, color: ink),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      ?icon,
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.chipLabel!
                              .copyWith(color: ink)
                              .merge(labelStyle),
                        ),
                      ),
                    ],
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

final class _ToggleChipPainter extends CustomPainter {
  const _ToggleChipPainter({
    required this.fill,
    required this.touch,
    required this.ring,
  });

  final Color fill;
  final ControlTouch touch;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    paintPiece(
      canvas,
      shape,
      color: fill,
      popped: touch.popped,
      pressed: touch.press,
    );
    if (touch.ring) paintRing(canvas, shape, ring, gap: 2);
  }

  @override
  bool shouldRepaint(_ToggleChipPainter old) => true;
}
