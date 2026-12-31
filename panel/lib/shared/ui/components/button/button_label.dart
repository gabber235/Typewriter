import "package:typewriter_panel/typewriter_panel.dart";

/// The label of a button. A changed label is typed: letters the old and new
/// text share stay, and only the rest is erased and typed again. With only a few
/// letters there is nothing to type, and the label would just blink. Those roll
/// over instead, each letter pushing the old one out. A label that is not
/// [typed] changes at once, since a value may change faster than that. So does
/// a label that only just came up, since nobody has read it yet.
///
/// The width goes straight to what the new text needs, so whatever stands beside
/// the button moves once and one way. A narrower one waits for the letters that
/// are still being erased, so text never stands outside of its button.
class ButtonLabel extends HookWidget {
  const ButtonLabel({
    required this.text,
    required this.style,
    required this.rippling,
    this.rippleAfter = 0,
    this.typed = true,
    this.wraps = false,
    super.key,
  });

  final String text;
  final TextStyle style;

  final bool typed;

  /// Whether a label at rest goes on below when it does not fit.
  final bool wraps;

  /// Whether a wave runs through the letters.
  final bool rippling;

  /// The beat at which the wave reaches the first letter.
  final double rippleAfter;

  static const _stroke = Duration(milliseconds: 22);
  static const _reading = Duration(milliseconds: 400);
  static const _roll = Duration(milliseconds: 420);

  /// The most letters that are too few to type.
  static const _few = 5;

  /// How far along a roll the old letters have left.
  static const _gone = 0.6;

  static bool _rolls(String old, String now) =>
      min(old.length, now.length) <= _few &&
      old.isNotEmpty &&
      now.isNotEmpty &&
      _sharedStart(old, now) == 0;

  @override
  Widget build(BuildContext context) {
    final read = useAnimationController(duration: _reading);
    useEffect(() {
      unawaited(read.forward());
      return null;
    }, [read]);
    final still =
        !typed || !read.isCompleted || MediaQuery.disableAnimationsOf(context);
    // An animation and not a timer, so it stops with everything else that moves.
    final typing = useAnimationController();
    final before = useRef(text);
    final target = useRef(text);
    String shown() {
      final (old, now) = (before.value, target.value);
      if (_rolls(old, now)) return typing.value < 0.5 ? old : now;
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
      typing.duration = _rolls(before.value, text)
          ? _roll
          : _stroke * (before.value.length + text.length - 2 * same);
      still ? typing.value = 1 : typing.forward(from: 0);
    }

    final needed = _measure(context, text);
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
      final (:lift, :opacity) = wave.letter(index, after: rippleAfter);
      return Transform.translate(
        offset: Offset(0, -3.5 * lift),
        child: Opacity(
          opacity: opacity,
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
          maxLines: wraps ? null : 1,
          softWrap: wraps,
          overflow: wraps ? null : TextOverflow.ellipsis,
        );
        final rolling = !typing.isCompleted && _rolls(before.value, text);
        if (move.isCompleted && now == text && wave.rests && !rolling) {
          return plain;
        }
        final room = to.value >= from.value
            ? width()
            : rolling
            ? lerpDouble(
                from.value,
                to.value,
                const Interval(
                  _gone,
                  1,
                  curve: Curves.easeInOutCubic,
                ).transform(typing.value),
              )!
            : max(width(), _measure(context, now).width);
        return SizedBox(
          width: room,
          height: needed.height,
          child: OverflowBox(
            alignment: AlignmentDirectional.centerStart,
            minWidth: 0,
            maxWidth: double.infinity,
            child: rolling
                ? _RollingLetters(
                    from: before.value,
                    to: text,
                    along: typing.value,
                    style: style,
                  )
                : wave.rests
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

  Size _measure(BuildContext context, String text) {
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

/// The letters of [from] leave upwards while those of [to] come from below, one
/// after the other.
class _RollingLetters extends StatelessWidget {
  const _RollingLetters({
    required this.from,
    required this.to,
    required this.along,
    required this.style,
  });

  final String from;
  final String to;
  final double along;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    Widget letters(String text, {required bool leaving}) {
      final characters = text.characters.toList();
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, character) in characters.indexed)
            Builder(
              builder: (context) {
                const over = ButtonLabel._gone;
                final late =
                    (leaving ? 0.25 : 1 - over) * index / characters.length;
                final moved = Curves.easeInOutCubic.transform(
                  clampDouble(
                    (along - late) / (leaving ? over - 0.25 : over),
                    0,
                    1,
                  ),
                );
                return Slide(
                  position: AlwaysStoppedAnimation(
                    Offset(0, leaving ? -0.7 * moved : 0.7 - 0.7 * moved),
                  ),
                  child: Opacity(
                    opacity: leaving ? 1 - moved : moved,
                    child: Text(character, style: style),
                  ),
                );
              },
            ),
        ],
      );
    }

    return Stack(
      children: [letters(from, leaving: true), letters(to, leaving: false)],
    );
  }
}

int _sharedStart(String one, String other) {
  var same = 0;
  while (same < min(one.length, other.length) && one[same] == other[same]) {
    same++;
  }
  return same;
}
