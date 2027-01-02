import "package:typewriter_panel/typewriter_panel.dart";

/// Whether text is enlarged so far that it needs more than one line.
bool hasEnlargedText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

/// Text that never breaks inside a word: where the longest word is wider than
/// the room, all of it is written smaller until that word fits.
///
/// Names such as `keeper_thanks` have no place to break, and enlarged text would
/// otherwise cut them in half.
class WholeWords extends StatelessWidget {
  const WholeWords({
    required this.text,
    required this.style,
    required this.builder,
    this.beside = 0,
    super.key,
  });

  final String text;
  final TextStyle? style;

  /// The width that what [builder] gives takes beside its text.
  final double beside;
  final Widget Function(BuildContext context, TextStyle style) builder;

  /// Smaller than this it is no longer read easily, so then it breaks after all.
  static const _smallest = 0.5;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style.merge(this.style);
      final room = constraints.maxWidth - beside;
      final widest = _widestWord(context, style);
      if (widest <= room || !room.isFinite) return builder(context, style);
      final smaller = max(_smallest, room / widest);
      return builder(
        context,
        style.copyWith(
          fontSize: style.fontSize! * smaller,
          letterSpacing: (style.letterSpacing ?? 0) * smaller,
        ),
      );
    },
  );

  double _widestWord(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final word in text.split(RegExp(r"\s+"))) {
      painter
        ..text = TextSpan(text: word, style: style)
        ..layout();
      widest = max(widest, painter.width);
    }
    painter.dispose();
    // A hair more, so rounding never breaks a word that just fits.
    return widest + 1;
  }
}
