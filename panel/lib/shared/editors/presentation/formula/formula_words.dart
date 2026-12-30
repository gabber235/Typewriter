import "package:typewriter_panel/typewriter_panel.dart";

/// A sentence about a formula. What stands between backticks in it is written
/// and colored as it is in the formula, and a name stands out from the words
/// around it.
class FormulaWords extends StatelessWidget {
  const FormulaWords(this.text, {this.style, this.maxLines, super.key});

  final String text;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final inks = FormulaInks.of(context).inWords;
    return TextWithCode(
      text,
      style: style,
      maxLines: maxLines,
      code: (code, style) => inkedFormula(
        FormulaReading.of(code),
        inks,
        style: style.technical.strong.copyWith(fontStyle: FontStyle.normal),
      ),
    );
  }
}
