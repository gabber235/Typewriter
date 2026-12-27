import "package:typewriter_panel/typewriter_panel.dart";

/// The label of a button. A changed label is typed: letters the old and new
/// text share stay, and only the rest is erased and typed again.
///
/// The width does not follow the typing. It goes straight to what the new text
/// needs, so whatever stands beside the button moves once and one way.
class ButtonLabel extends HookWidget {
  const ButtonLabel({
    required this.text,
    required this.style,
    required this.rippling,
    this.rippleAfter = 0,
    super.key,
  });

  final String text;
  final TextStyle style;

  /// Whether a wave runs through the letters.
  final bool rippling;

  /// The beat at which the wave reaches the first letter.
  final double rippleAfter;

  static const _stroke = Duration(milliseconds: 22);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final shown = useState(text);
    useEffect(() {
      if (shown.value == text) return null;
      if (still) {
        shown.value = text;
        return null;
      }
      final typing = Timer.periodic(_stroke, (timer) {
        final now = shown.value;
        shown.value = text.startsWith(now)
            ? text.substring(0, now.length + 1)
            : now.substring(0, now.length - 1);
        if (shown.value == text) timer.cancel();
      });
      return typing.cancel;
    }, [text]);

    final needed = _measure(context);
    final move = useAnimationController(
      duration: const Duration(milliseconds: 240),
      initialValue: 1,
    );
    final from = useRef(needed.width);
    final to = useRef(needed.width);
    double width() => lerpDouble(
      from.value,
      to.value,
      Curves.easeInOutCubic.transform(move.value),
    )!;
    if (to.value != needed.width) {
      from.value = still ? needed.width : width();
      to.value = needed.width;
      still ? move.value = 1 : move.forward(from: 0);
    }

    final wave = useButtonWave(active: rippling);
    Widget letter(int index, String character) {
      final since = wave.beat - rippleAfter - index * 0.07;
      final height = since < 0 ? 0.0 : max(0.0, sin(2 * pi * since));
      return Transform.translate(
        offset: Offset(0, -3.5 * height * wave.force),
        child: Opacity(
          opacity: 1 - 0.4 * (1 - height) * wave.force,
          child: Text(character, style: style),
        ),
      );
    }

    return AnimatedBuilder(
      animation: Listenable.merge([move, wave.listenable]),
      builder: (context, _) {
        // At rest the label is plain text, which may be cut short to fit.
        final plain = Text(
          shown.value,
          style: style,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        );
        if (move.isCompleted && shown.value == text && wave.rests) {
          return plain;
        }
        return SizedBox(
          width: width(),
          height: needed.height,
          child: OverflowBox(
            alignment: AlignmentDirectional.centerStart,
            minWidth: 0,
            maxWidth: double.infinity,
            child: wave.rests
                ? plain
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (index, character)
                          in shown.value.characters.indexed)
                        letter(index, character),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Size _measure(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final size = painter.size;
    painter.dispose();
    return size;
  }
}
