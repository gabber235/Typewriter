import "package:typewriter_panel/typewriter_panel.dart";

/// Says what a person waits for. It is typed letter by letter, and then a wave
/// runs through it, as through everything that is at work.
///
/// The letters have their place from the start, so nothing moves while they
/// come. A screen reader hears the whole text at once, also when it changes.
class TypedText extends HookWidget {
  const TypedText(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  static const _letter = Duration(milliseconds: 42);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final typing = useAnimationController(duration: _letter * text.length);
    final typed = useState(false);
    useEffect(() {
      typed.value = still;
      if (still) {
        typing.value = 1;
        return null;
      }
      void done(AnimationStatus status) => typed.value = status.isCompleted;
      typing.addStatusListener(done);
      unawaited(typing.forward(from: 0));
      return () => typing.removeStatusListener(done);
    }, [text, still]);
    final wave = useButtonWave(active: typed.value);
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    return Semantics(
      liveRegion: true,
      label: text,
      excludeSemantics: true,
      child: CustomPaint(
        foregroundPainter: _TypedPainter(
          letters: _Letters(
            text,
            style: style,
            scaler: MediaQuery.textScalerOf(context),
            direction: Directionality.of(context),
          ),
          caret: context.colors.brand,
          typing: typing,
          wave: wave,
        ),
        // Holds the place of the letters.
        child: Text(
          text,
          textAlign: TextAlign.center,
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
    required this.scaler,
    required this.direction,
  });

  final String text;
  final TextStyle style;
  final TextScaler scaler;
  final TextDirection direction;

  TextPainter paint(String text, {double opacity = 1}) => TextPainter(
    text: TextSpan(
      text: text,
      style: style.copyWith(
        color: style.color?.withValues(alpha: style.color!.a * opacity),
      ),
    ),
    textAlign: TextAlign.center,
    textScaler: scaler,
    textDirection: direction,
  );

  @override
  bool operator ==(Object other) =>
      other is _Letters &&
      other.text == text &&
      other.style == style &&
      other.scaler == scaler &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(text, style, scaler, direction);
}

class _TypedPainter extends CustomPainter {
  _TypedPainter({
    required this.letters,
    required this.caret,
    required this.typing,
    required this.wave,
  }) : super(repaint: Listenable.merge([typing, wave.listenable]));

  final _Letters letters;
  final Color caret;
  final Animation<double> typing;
  final ButtonWave wave;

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

    // The wave takes over from the caret.
    final lit = 1 - wave.force;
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
