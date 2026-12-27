import "package:typewriter_panel/typewriter_panel.dart";

/// Turns one thing on or off at once.
///
/// The knob lies flat in its track and pops out a little once a person reaches
/// it. Space, Enter or a click anywhere on the control or its [label] turns it.
class Switch extends HookWidget {
  const Switch({
    required this.value,
    required this.onChanged,
    this.label,
    this.labelLeads = true,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.statesController,
    this.trackColor,
    this.knobColor,
    this.padding,
    super.key,
  });

  final bool value;

  /// Receives the new value, or null while it cannot be changed.
  final ValueChanged<bool>? onChanged;

  /// Says what it turns on. The whole row then belongs to the switch.
  final Widget? label;
  final bool labelLeads;

  /// What a screen reader says for a switch whose label stands elsewhere.
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final WidgetStatesController? statesController;
  final Color? trackColor;
  final Color? knobColor;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final on = useSpringTo(
      value ? 1 : 0,
      still: still,
      stiffness: 900,
      damping: 40,
    );
    useListenable(on.controller);
    final colors = context.colors;
    final well = WellColors.of(context);
    final track = trackColor ?? colors.brand;
    final onChanged = this.onChanged;
    return MergeSemantics(
      child: Semantics(
        label: semanticLabel,
        toggled: value,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged(!value),
        child: ControlDetector(
          onPressed: onChanged == null ? null : () => onChanged(!value),
          label: label,
          labelLeads: labelLeads,
          focusNode: focusNode,
          autofocus: autofocus,
          statesController: statesController,
          padding: padding,
          builder: (context, touch) => CustomPaint(
            size: const Size(46, 26),
            painter: _SwitchPainter(
              on: on.value,
              touch: touch,
              well: well,
              track: track,
              knob: knobColor,
              ring: colors.focusRing,
            ),
          ),
        ),
      ),
    );
  }
}

final class _SwitchPainter extends CustomPainter {
  const _SwitchPainter({
    required this.on,
    required this.touch,
    required this.well,
    required this.track,
    required this.knob,
    required this.ring,
  });

  final double on;
  final ControlTouch touch;
  final WellColors well;
  final Color track;
  final Color? knob;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final amount = clampDouble(on, 0, 1);
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    paintWell(
      canvas,
      shape,
      colors: WellColors(
        fill: Color.lerp(well.fill, track, amount)!,
        shade: Color.lerp(
          well.shade,
          Color.lerp(track, Colors.black, 0.38),
          amount,
        )!,
        light: well.light.withValues(alpha: well.light.a * (1 - amount * 0.4)),
      ),
      // It lies a little deeper while it is on, so on and off differ without
      // their color as well.
      sunk: max(touch.reach, amount),
    );

    const room = 3.0;
    final height = size.height - room * 2;
    final width = height + 4 * clampDouble(touch.press, 0, 1);
    final left = room + (size.width - room * 2 - width) * on;
    paintPiece(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, room, width, height),
        Radius.circular(height / 2),
      ),
      color:
          knob ??
          Color.lerp(const Color(0xFFB9BCC4), const Color(0xFFFFFFFF), amount)!,
      popped: touch.popped,
    );
    if (touch.ring) paintRing(canvas, shape, ring, gap: 3);
  }

  @override
  bool shouldRepaint(_SwitchPainter old) =>
      old.on != on ||
      old.touch.reach != touch.reach ||
      old.touch.press != touch.press ||
      old.touch.ring != touch.ring ||
      old.well != well ||
      old.track != track ||
      old.knob != knob;
}
