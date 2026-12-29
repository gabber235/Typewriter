import "package:typewriter_panel/typewriter_panel.dart";

/// A sentence that names parts of something a person typed, such as a formula.
/// What stands between backticks in it is written the way it is typed there.
class TextWithCode extends StatelessWidget {
  const TextWithCode(this.text, {this.style, this.maxLines, super.key});

  final String text;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    if (!text.contains("`")) {
      return Text(
        text,
        style: this.style,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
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
      overflow: overflow,
    );
  }
}

extension TextWithCodeX on String {
  /// This sentence for a place that only takes plain text, such as what a
  /// screen reader says.
  String get withoutCodeMarks => replaceAll("`", "");
}
