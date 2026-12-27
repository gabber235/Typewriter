import "package:typewriter_panel/typewriter_panel.dart";

/// Text that ink covers until it is [shown], as in a letter that was censored.
///
/// Letters keep their place, so nothing around them moves. Showing them wipes
/// the ink away in reading order. While [busy] a light runs over the ink, for
/// text that is still being made. Covered text cannot be selected, and a screen
/// reader does not hear it.
class InkedText extends HookWidget {
  const InkedText(
    this.text, {
    required this.shown,
    this.prefix = "",
    this.busy = false,
    this.style,
    this.maxLines,
    super.key,
  });

  final String text;
  final bool shown;

  /// What stands before [text] and is no secret.
  final String prefix;
  final bool busy;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final wiped = useAnimationController(initialValue: shown ? 1 : 0);
    final still = MediaQuery.disableAnimationsOf(context);
    useEffect(() {
      final end = shown ? 1.0 : 0.0;
      if (wiped.value == end) return null;
      if (still) {
        wiped.value = end;
      } else {
        final letters = clampDouble(text.length * 16, 180, 620);
        unawaited(
          wiped.animateTo(
            end,
            duration: Duration(milliseconds: letters.round()),
            curve: Curves.easeInOut,
          ),
        );
      }
      return null;
    }, [shown]);
    final light = useShimmer(active: busy);
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final ink = style.color ?? Surface.foregroundOf(context);

    return AnimatedBuilder(
      animation: wiped,
      builder: (context, _) {
        // Its status tells nothing: covering it again also completes.
        final clean = wiped.value == 1;
        final clear = (text.length * wiped.value).floor();
        final words = Text.rich(
          TextSpan(
            text: prefix + text.substring(0, clear),
            children: [
              TextSpan(
                text: text.substring(clear),
                style: style.copyWith(color: ink.withValues(alpha: 0)),
              ),
            ],
          ),
          style: style,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          semanticsLabel: clean ? null : "${prefix}hidden",
        );
        // On its own, so a screen reader reads the text and nothing around it.
        if (clean) return Semantics(container: true, child: words);
        return SelectionContainer.disabled(
          child: CustomPaint(
            foregroundPainter: _InkPainter(
              text: TextSpan(text: prefix + text, style: style),
              from: prefix.length + clear,
              maxLines: maxLines,
              scaler: MediaQuery.textScalerOf(context),
              direction: Directionality.of(context),
              ink: ink,
              light: light,
            ),
            child: words,
          ),
        );
      },
    );
  }
}

final class _InkPainter extends CustomPainter {
  _InkPainter({
    required this.text,
    required this.from,
    required this.maxLines,
    required this.scaler,
    required this.direction,
    required this.ink,
    required this.light,
  }) : super(repaint: light);

  final TextSpan text;

  /// The first letter that is still covered.
  final int from;
  final int? maxLines;
  final TextScaler scaler;
  final TextDirection direction;
  final Color ink;
  final ShimmerLight light;

  @override
  void paint(Canvas canvas, Size size) {
    final words = TextPainter(
      text: text,
      maxLines: maxLines,
      textScaler: scaler,
      textDirection: direction,
    )..layout(maxWidth: size.width);
    final covered = words.getBoxesForSelection(
      TextSelection(baseOffset: from, extentOffset: text.text!.length),
    );
    final shader = light.over(Offset.zero & size, ink, rest: 0.22, lit: 0.42);
    final paint = Paint()
      ..shader = shader
      ..color = ink.withValues(
        alpha: (shader == null ? ink.a * 0.22 : 1) * light.presence,
      );
    for (final box in covered) {
      final area = box.toRect().intersect(Offset.zero & size);
      if (area.isEmpty) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            area.left,
            area.top + area.height * 0.14,
            area.right,
            area.bottom - area.height * 0.14,
          ),
          Radius.circular(area.height * 0.18),
        ),
        paint,
      );
    }
    words.dispose();
  }

  @override
  bool shouldRepaint(_InkPainter old) =>
      old.from != from || old.text != text || old.ink != ink;
}

/// Something that not everybody who sees the screen should read, such as a join
/// code. Pressing it shows it, and pressing it again covers it.
///
/// It covers itself after [_forgotten], since people forget to. Copying needs no
/// showing, so put a copy button beside it.
class HiddenText extends HookWidget {
  const HiddenText(
    this.text, {
    required this.what,
    this.prefix = "",
    this.style,
    super.key,
  });

  final String text;

  /// What it is, such as "join code".
  final String what;
  final String prefix;
  final TextStyle? style;

  static const _forgotten = Duration(seconds: 30);

  @override
  Widget build(BuildContext context) {
    final shown = useState(false);
    useEffect(
      () => shown.value
          ? Timer(_forgotten, () => shown.value = false).cancel
          : null,
      [shown.value],
    );
    return Pressable(
      tooltip: shown.value ? "Hide the $what" : "Show the $what",
      label: shown.value ? "$what $prefix$text, shown" : "$what, hidden",
      radius: context.shapes.small,
      onPressed: () => shown.value = !shown.value,
      child: InkedText(
        text,
        shown: shown.value,
        prefix: prefix,
        style: style,
        maxLines: 1,
      ),
    );
  }
}
