import "package:typewriter_panel/typewriter_panel.dart";

/// Words that are typed letter by letter.
///
/// By itself it says what a person waits for: once it is typed, a wave runs
/// through it, as through everything that is at work. [TypedText.told] only has
/// something to say, so then the caret goes out and it stands still.
///
/// The letters have their place from the start, so nothing moves while they
/// come. A screen reader hears the whole text at once, also when it changes.
class TypedText extends HookWidget {
  const TypedText(
    this.text, {
    this.style,
    this.after = Duration.zero,
    super.key,
  }) : _waits = true;

  const TypedText.told(this.text, {this.style, super.key})
    : _waits = false,
      after = Duration.zero;

  final String text;

  /// How long ago its first letter came, where it goes on with the same text
  /// somewhere else.
  final Duration after;
  final TextStyle? style;
  final bool _waits;

  static const _letter = Duration(milliseconds: 42);

  /// How long the caret stays once there is nothing left to type.
  static const _lingers = Duration(milliseconds: 1400);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final typing = useAnimationController(duration: _letter * text.length);
    final here = min<double>(
      1,
      after.inMicroseconds / typing.duration!.inMicroseconds,
    );
    final typed = useState(here == 1);
    useEffect(() {
      typed.value = still || here == 1;
      if (typed.value) {
        typing.value = 1;
        return null;
      }
      void done(AnimationStatus status) => typed.value = status.isCompleted;
      typing.addStatusListener(done);
      unawaited(typing.forward(from: here));
      return () => typing.removeStatusListener(done);
    }, [text, still]);
    final wave = useButtonWave(
      active: _waits && typed.value,
      ran: here == 1 ? after - typing.duration! : Duration.zero,
    );
    final rest = useAnimationController(duration: _lingers);
    useEffect(() {
      if (_waits || !typed.value) {
        rest.value = 0;
      } else if (still) {
        rest.value = 1;
      } else {
        unawaited(rest.forward(from: 0));
      }
      return null;
    }, [typed.value, still]);
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final align = DefaultTextStyle.of(context).textAlign ?? TextAlign.center;
    return Semantics(
      liveRegion: _waits,
      label: text,
      excludeSemantics: true,
      child: CustomPaint(
        foregroundPainter: _TypedPainter(
          letters: _Letters(
            text,
            style: style,
            align: align,
            scaler: MediaQuery.textScalerOf(context),
            direction: Directionality.of(context),
          ),
          caret: context.colors.brand,
          typing: typing,
          wave: wave,
          rest: rest,
        ),
        // Holds the place of the letters.
        child: Text(
          text,
          textAlign: align,
          style: style.copyWith(color: style.color?.withValues(alpha: 0)),
        ),
      ),
    );
  }
}

/// A text of which each letter can stand somewhere else.
@immutable
class _Letters {
  const _Letters(
    this.text, {
    required this.style,
    required this.align,
    required this.scaler,
    required this.direction,
  });

  final String text;
  final TextStyle style;
  final TextAlign align;
  final TextScaler scaler;
  final TextDirection direction;

  TextPainter paint(String text, {double opacity = 1}) => TextPainter(
    text: TextSpan(
      text: text,
      style: style.copyWith(
        color: style.color?.withValues(alpha: style.color!.a * opacity),
      ),
    ),
    textAlign: align,
    textScaler: scaler,
    textDirection: direction,
  );

  @override
  bool operator ==(Object other) =>
      other is _Letters &&
      other.text == text &&
      other.style == style &&
      other.align == align &&
      other.scaler == scaler &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(text, style, align, scaler, direction);
}

class _TypedPainter extends CustomPainter {
  _TypedPainter({
    required this.letters,
    required this.caret,
    required this.typing,
    required this.wave,
    required this.rest,
  }) : super(repaint: Listenable.merge([typing, wave.listenable, rest]));

  final _Letters letters;
  final Color caret;
  final Animation<double> typing;
  final ButtonWave wave;
  final Animation<double> rest;

  static const _goesOut = Interval(0.75, 1);

  @override
  void paint(Canvas canvas, Size size) {
    final whole = letters.paint(letters.text)
      ..layout(minWidth: size.width, maxWidth: size.width);
    final height = whole.preferredLineHeight;
    Offset placeOf(int offset) =>
        whole.getOffsetForCaret(TextPosition(offset: offset), Rect.zero);

    final characters = letters.text.characters.toList();
    final typed = (typing.value * characters.length).floor();
    var offset = 0;
    for (final (index, character) in characters.take(typed).indexed) {
      final (:lift, :opacity) = wave.letter(index);
      letters.paint(character, opacity: opacity)
        ..layout()
        ..paint(canvas, placeOf(offset) - Offset(0, lift * height * 0.2))
        ..dispose();
      offset += character.length;
    }

    // The wave takes over from the caret, or it goes out.
    final lit = (1 - wave.force) * (1 - _goesOut.transform(rest.value));
    if (lit > 0) {
      final at = placeOf(offset);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            at.dx + height * 0.1,
            at.dy + height * 0.14,
            max(2, height * 0.085),
            height * 0.72,
          ),
          Radius.circular(height * 0.05),
        ),
        Paint()..color = caret.withValues(alpha: caret.a * lit),
      );
    }
    whole.dispose();
  }

  @override
  bool shouldRepaint(_TypedPainter old) =>
      old.letters != letters || old.caret != caret;
}
