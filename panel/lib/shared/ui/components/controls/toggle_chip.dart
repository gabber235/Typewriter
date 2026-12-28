import "package:typewriter_panel/typewriter_panel.dart";

/// Turns one of several small things on or off where all of them stay in view.
///
/// Use it for a handful of short names, such as roles or suggested values.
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
    this.staysOn = false,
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

  /// Whether it is on for good right now, such as the only role someone has.
  /// It then cannot be changed, but does not look unavailable either.
  final bool staysOn;

  @override
  Widget build(BuildContext context) {
    final colors = ButtonPalette.of(
      context,
      strength: ButtonStrength.soft,
      color: selected ? color ?? context.colors.brand : null,
      available: true,
      on: Surface.colorOf(context),
    );
    const radius = 8.0;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged!(!selected),
        child: ControlDetector(
          focusNode: focusNode,
          tooltip: tooltip,
          bounces: false,
          fades: !staysOn,
          onPressed: onChanged == null ? null : () => onChanged!(!selected),
          builder: (context, touch) {
            // Hovering looks exactly like it does on a button.
            final paint = ButtonPaint(
              strength: ButtonStrength.soft,
              colors: colors,
              radius: radius,
              hover: touch.reach,
              press: touch.press,
              focused: touch.ring,
              // A chip is small, and so is its step.
              rise: 2.5,
            );
            return Bone(
              radius: radius,
              child: CustomPaint(
                painter: paint.base,
                child: Transform.translate(
                  offset: Offset(0, paint.travel),
                  child: CustomPaint(
                    painter: paint.face,
                    child: Shine(
                      active: onChanged != null,
                      color: colors.light,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(radius),
                      ),
                      child: _content(context, colors.content),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Color ink) => Padding(
    padding:
        padding ??
        EdgeInsets.symmetric(horizontal: 10, vertical: context.spacing.space1),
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
  );
}
