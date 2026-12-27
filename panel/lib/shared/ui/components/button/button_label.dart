import "package:typewriter_panel/typewriter_panel.dart";

/// The label of a button. A changed label is typed: letters the old and new
/// text share stay, and only the rest is erased and typed again. A label that
/// is not [typed] changes at once, since a value may change faster than that.
///
/// The width does not follow the typing. It goes straight to what the new text
/// needs, so whatever stands beside the button moves once and one way.
class ButtonLabel extends HookWidget {
  const ButtonLabel({
    required this.text,
    required this.style,
    required this.rippling,
    this.rippleAfter = 0,
    this.typed = true,
    super.key,
  });

  final String text;
  final TextStyle style;

  final bool typed;

  /// Whether a wave runs through the letters.
  final bool rippling;

  /// The beat at which the wave reaches the first letter.
  final double rippleAfter;

  static const _stroke = Duration(milliseconds: 22);

  @override
  Widget build(BuildContext context) {
    final still = !typed || MediaQuery.disableAnimationsOf(context);
    // An animation and not a timer, so it stops with everything else that moves.
    final typing = useAnimationController();
    final before = useRef(text);
    final target = useRef(text);
    String shown() {
      final (old, now) = (before.value, target.value);
      final same = _sharedStart(old, now);
      final erased = old.length - same;
      final step = (typing.value * (erased + now.length - same)).floor();
      return typing.isCompleted || old == now
          ? now
          : step <= erased
          ? old.substring(0, old.length - step)
          : now.substring(0, same + step - erased);
    }

    if (target.value != text) {
      before.value = shown();
      target.value = text;
      final same = _sharedStart(before.value, text);
      typing.duration =
          _stroke * (before.value.length + text.length - 2 * same);
      still ? typing.value = 1 : typing.forward(from: 0);
    }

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
      animation: Listenable.merge([typing, move, wave.listenable]),
      builder: (context, _) {
        final now = shown();
        // At rest the label is plain text, which may be cut short to fit.
        final plain = Text(
          now,
          style: style,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        );
        if (move.isCompleted && now == text && wave.rests) {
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
                      for (final (index, character) in now.characters.indexed)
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

int _sharedStart(String one, String other) {
  var same = 0;
  while (same < min(one.length, other.length) && one[same] == other[same]) {
    same++;
  }
  return same;
}
