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
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final inks = FormulaInks.of(context);
    return Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in text.split("`").indexed)
            if (part.isNotEmpty)
              if (index.isOdd)
                inkedFormula(
                  FormulaReading.of(part),
                  inks.inWords,
                  style: style.technical.strong.copyWith(
                    fontStyle: FontStyle.normal,
                  ),
                )
              else
                TextSpan(text: part),
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
