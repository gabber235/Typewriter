import "package:typewriter_panel/typewriter_panel.dart";

/// One option of a [RadioList].
@immutable
final class RadioOption<T> {
  const RadioOption({
    required this.value,
    required this.label,
    this.detail,
    this.enabled = true,
  });

  final T value;
  final Widget label;

  /// Tells more about the option below its label.
  final Widget? detail;
  final bool enabled;
}

/// Picks exactly one of a few options that each need room for an explanation.
///
/// Without explanations, a [ChoiceControl] says the same in less space. The
/// arrow keys go from option to option and pick on the way, like a row of
/// buttons where only one stays down.
class RadioList<T> extends HookWidget {
  const RadioList({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.padding,
    super.key,
  });

  final List<RadioOption<T>> options;
  final T? selected;
  final ValueChanged<T> onSelected;
  final bool enabled;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final option in options)
          _Radio<T>(
            option: option,
            selected: option.value == selected,
            padding: padding,
            onSelected: enabled && option.enabled
                ? () => onSelected(option.value)
                : null,
          ),
      ],
    ),
  );
}

class _Radio<T> extends HookWidget {
  const _Radio({
    required this.option,
    required this.selected,
    required this.onSelected,
    required this.padding,
  });

  final RadioOption<T> option;
  final bool selected;
  final VoidCallback? onSelected;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final filled = useSpringTo(
      selected ? 1 : 0,
      still: still,
      // Going away without a bounce, which would show a speck of it again.
      stiffness: selected ? 1100 : 1600,
      damping: selected ? 46 : 80,
    );
    useListenable(filled.controller);
    final well = WellColors.of(context);
    final colors = context.colors;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        enabled: onSelected != null,
        onTap: onSelected,
        child: ControlDetector(
          onPressed: onSelected,
          padding: padding,
          label: option.detail == null
              ? option.label
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    option.label,
                    DefaultTextStyle.merge(
                      style: Theme.of(context).textTheme.bodySmall!
                          .copyWith(color: colors.contentSecondary),
                      child: option.detail!,
                    ),
                  ],
                ),
          builder: (context, touch) => CustomPaint(
            size: const Size.square(20),
            painter: _RadioPainter(
              filled: filled.value,
              touch: touch,
              well: well,
              color: colors.brand,
              ring: colors.focusRing,
            ),
          ),
        ),
      ),
    );
  }
}

final class _RadioPainter extends CustomPainter {
  const _RadioPainter({
    required this.filled,
    required this.touch,
    required this.well,
    required this.color,
    required this.ring,
  });

  final double filled;
  final ControlTouch touch;
  final WellColors well;
  final Color color;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    RRect round(double diameter) => RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: diameter,
        height: diameter,
      ),
      Radius.circular(diameter / 2),
    );
    final hole = round(size.width);
    paintWell(canvas, hole, colors: well, sunk: touch.reach, depth: 2);
    var lift = 0.0;
    if (filled > 0) {
      // The whole disc is the piece that pops out, and its dot rides along.
      final diameter = size.width * filled * (1 + 0.12 * touch.popped);
      lift = paintPiece(
        canvas,
        round(diameter),
        color: color,
        popped: touch.popped,
        pressed: touch.press,
      );
      canvas.drawRRect(
        round(diameter * 0.44).shift(Offset(0, lift)),
        Paint()..color = Colors.white,
      );
    }
    if (touch.ring) {
      paintRing(canvas, hole.shift(Offset(0, lift)), ring, gap: 4);
    }
  }

  @override
  bool shouldRepaint(_RadioPainter old) => true;
}
