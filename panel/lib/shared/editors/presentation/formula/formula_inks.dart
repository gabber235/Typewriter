import "package:typewriter_panel/typewriter_panel.dart";

/// The colors a formula is written in, readable on what is behind it.
///
/// What a person looks for stands out: names and numbers. What only holds it
/// together steps back.
final class FormulaInks {
  FormulaInks.on(Color background, {required TypewriterColors colors})
    : _styles = {
        for (final ink in FormulaInk.values)
          ink: _styleOf(ink, colors, background),
      },
      wrong = colors.contentDanger.readableOn(background, contrast: 3),
      mark = colors.contentPrimary.withValues(alpha: 0.1),
      found = colors.warning.withValues(alpha: 0.28),
      _mention = _styleOf(FormulaInk.function, colors, background);

  const FormulaInks._(
    this._styles,
    this.wrong,
    this.mark,
    this.found,
    this._mention,
  );

  factory FormulaInks.of(BuildContext context, {Color? background}) =>
      FormulaInks.on(
        background ?? Surface.colorOf(context),
        colors: context.colors,
      );

  static const _violet = Color(0xFF9B6CF0);
  static const _green = Color(0xFF3E9E63);
  static const _amber = Color(0xFFD9822B);
  static const _blue = Color(0xFF2F86E0);
  static const _teal = Color(0xFF12998A);
  static const _rose = Color(0xFFD1578F);

  final Map<FormulaInk, TextStyle> _styles;
  final TextStyle _mention;

  /// The same inks for a piece of a formula in a sentence. A plain name has the
  /// color of the sentence there, so it gets one of its own.
  FormulaInks get inWords => FormulaInks._(
    {
      ..._styles,
      for (final ink in const [
        FormulaInk.name,
        FormulaInk.member,
        FormulaInk.unknown,
        FormulaInk.local,
        FormulaInk.argument,
        FormulaInk.operator,
        FormulaInk.bracket,
      ])
        ink: _mention,
    },
    wrong,
    mark,
    found,
    _mention,
  );

  /// Below what is wrong.
  final Color wrong;

  /// Behind a bracket and its other half, and behind every use of a name.
  final Color mark;

  /// Behind what a person searches for.
  final Color found;

  TextStyle styleOf(FormulaInk ink) => _styles[ink]!;

  static TextStyle _styleOf(
    FormulaInk ink,
    TypewriterColors colors,
    Color background,
  ) {
    TextStyle plain(Color color) =>
        TextStyle(color: color.readableOn(background));
    return switch (ink) {
      FormulaInk.keyword => plain(_violet).strong,
      FormulaInk.constant || FormulaInk.number => plain(_amber),
      FormulaInk.text => plain(_green),
      FormulaInk.escape || FormulaInk.hole || FormulaInk.format => plain(_rose),
      FormulaInk.type => plain(_teal),
      FormulaInk.function => plain(_blue),
      FormulaInk.name ||
      FormulaInk.member ||
      FormulaInk.unknown => plain(colors.contentPrimary),
      FormulaInk.local => plain(
        colors.contentPrimary,
      ).copyWith(fontStyle: FontStyle.italic),
      FormulaInk.comment => plain(colors.contentHelper),
      FormulaInk.argument ||
      FormulaInk.operator ||
      FormulaInk.bracket => plain(colors.contentSecondary),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is FormulaInks &&
      other.wrong == wrong &&
      other.mark == mark &&
      mapEquals(other._styles, _styles);

  @override
  int get hashCode => Object.hash(wrong, mark);
}

/// Text of a formula, such as in a list or an explanation, in the inks it has
/// where it is written.
TextSpan inkedFormula(
  FormulaReading reading,
  FormulaInks inks, {
  TextStyle? style,
}) {
  final children = <TextSpan>[];
  var from = 0;
  for (final span in reading.inks) {
    if (span.start > from) {
      children.add(TextSpan(text: reading.source.substring(from, span.start)));
    }
    children.add(
      TextSpan(
        text: reading.source.substring(span.start, span.end),
        style: inks.styleOf(span.ink),
      ),
    );
    from = span.end;
  }
  if (from < reading.source.length) {
    children.add(TextSpan(text: reading.source.substring(from)));
  }
  return TextSpan(style: style, children: children);
}
