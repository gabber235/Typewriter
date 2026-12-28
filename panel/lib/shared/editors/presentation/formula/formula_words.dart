import "package:typewriter_panel/typewriter_panel.dart";

/// A sentence about a formula. What stands between backticks in it is written
/// as it is in the formula.
class FormulaWords extends StatelessWidget {
  const FormulaWords(this.text, {this.style, this.maxLines, super.key});

  final String text;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    return Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in text.split("`").indexed)
            if (part.isNotEmpty)
              TextSpan(
                text: part,
                style: index.isOdd
                    ? style.technical.copyWith(fontStyle: FontStyle.normal)
                    : null,
              ),
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
