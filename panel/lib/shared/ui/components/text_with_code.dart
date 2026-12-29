import "package:typewriter_panel/typewriter_panel.dart";

/// A sentence that names parts of something a person typed, such as a formula.
/// What stands between backticks in it is written the way it is typed there.
class TextWithCode extends StatelessWidget {
  const TextWithCode(
    this.text, {
    this.style,
    this.maxLines,
    this.code = _typed,
    super.key,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;

  /// Writes what stands between backticks, in a sentence of the given style.
  final InlineSpan Function(String code, TextStyle style) code;

  static InlineSpan _typed(String code, TextStyle style) => TextSpan(
    text: code,
    style: style.technical.copyWith(fontStyle: FontStyle.normal),
  );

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
              if (index.isOdd) code(part, style) else TextSpan(text: part),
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
