import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A text that looks while a person edits it like its [markup] makes it look,
/// with the tags themselves stepped back.
class MarkupTextController extends TextEditingController {
  MarkupTextController({required this.markup, super.text});

  final skir.TextMarkup markup;
  (String, List<MarkedSpan>)? _read;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    final text = this.text;
    final known = _read;
    final spans = known != null && known.$1 == text
        ? known.$2
        : markup.spansOf(text);
    _read = (text, spans);
    final ground = WellColors.of(context).fill;
    final quiet = TextStyle(color: context.colors.contentHelper);
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;

    final children = <TextSpan>[];
    void add(int start, int end, TextStyle? look) {
      if (end <= start) return;
      final from = composing.start.clamp(start, end);
      final to = composing.end.clamp(start, end);
      if (from == to) {
        children.add(TextSpan(text: text.substring(start, end), style: look));
        return;
      }
      add(start, from, look);
      children.add(
        TextSpan(
          text: text.substring(from, to),
          style: (look ?? const TextStyle()).copyWith(
            decoration: TextDecoration.underline,
          ),
        ),
      );
      add(to, end, look);
    }

    var from = 0;
    for (final span in spans) {
      add(from, span.start, null);
      add(span.start, span.end, span.look?.styleOn(ground) ?? quiet);
      from = span.end;
    }
    add(from, text.length, null);
    return TextSpan(style: style, children: children);
  }
}
