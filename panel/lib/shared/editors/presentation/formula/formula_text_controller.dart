import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The text of a formula as a person edits it, painted in its inks and with a
/// wavy line under what is wrong.
class FormulaTextController extends TextEditingController {
  FormulaTextController({
    super.text,
    this.grammar = FormulaGrammar.expression,
    this.markup,
  });

  final FormulaGrammar grammar;

  /// What the tags in the texts of the formula do, when it gives such a text.
  final skir.TextMarkup? markup;
  FormulaReading? _reading;
  List<TextRange> _wrong = const [];
  _Painted? _painted;

  /// The text as it is read now.
  FormulaReading get reading {
    final known = _reading;
    return known != null && known.source == text
        ? known
        : _reading = FormulaReading.of(text, grammar: grammar);
  }

  /// The parts to underline.
  void underline(List<TextRange> ranges) {
    if (listEquals(_wrong, ranges)) return;
    _wrong = ranges;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final ground = _behind(context);
    final inks = FormulaInks.of(context, background: ground);
    final painted = _painted;
    // The same span again leaves the laid out text as it is, so moving the
    // caret through a long formula costs nothing.
    if (painted != null &&
        painted.reading == reading &&
        painted.wrong == _wrong &&
        painted.composing == composing &&
        painted.style == style &&
        painted.inks == inks) {
      return painted.span;
    }
    final span = _paint(inks, ground, composing, style);
    _painted = _Painted(reading, _wrong, composing, style, inks, span);
    return span;
  }

  Color _behind(BuildContext context) =>
      FormulaGround.maybeOf(context) ?? WellColors.of(context).fill;

  TextSpan _paint(
    FormulaInks inks,
    Color ground,
    TextRange composing,
    TextStyle? style,
  ) {
    final spans = reading.inks;
    final wrong = [for (final range in _wrong) _visible(range)];
    final marked = [
      if (markup case final markup?)
        for (final parts in reading.texts)
          ...markup.spansOf(text, parts: parts),
    ]..sort((a, b) => a.start - b.start);
    final edges = <int>{
      0,
      text.length,
      for (final span in spans) ...[span.start, span.end],
      for (final range in wrong) ...[range.start, range.end],
      for (final span in marked) ...[span.start, span.end],
      if (composing.isValid) ...[composing.start, composing.end],
    }.where((edge) => edge <= text.length).sorted((a, b) => a - b);
    final children = <TextSpan>[];
    var at = 0;
    var mark = 0;
    for (var edge = 0; edge + 1 < edges.length; edge++) {
      final start = edges[edge];
      final end = edges[edge + 1];
      while (at < spans.length && spans[at].end <= start) {
        at++;
      }
      final inked = at < spans.length && spans[at].start <= start;
      while (mark < marked.length && marked[mark].end <= start) {
        mark++;
      }
      final written = inks.styleOf(inked ? spans[at].ink : FormulaInk.name);
      final ink = mark < marked.length && marked[mark].start <= start
          ? switch (marked[mark].look) {
              final look? => written.merge(look.styleOn(ground)),
              null => inks.styleOf(FormulaInk.comment),
            }
          : written;
      final isWrong = wrong.any(
        (range) => range.start <= start && end <= range.end,
      );
      final composes =
          composing.isValid && composing.start <= start && end <= composing.end;
      children.add(
        TextSpan(
          text: text.substring(start, end),
          style: isWrong
              ? ink.copyWith(
                  decoration: TextDecoration.underline,
                  decorationStyle: TextDecorationStyle.wavy,
                  decorationColor: inks.wrong,
                )
              : composes
              ? ink.copyWith(decoration: TextDecoration.underline)
              : ink,
        ),
      );
    }
    return TextSpan(style: style, children: children);
  }

  /// [range], or the letter beside it when it is empty, since a line needs
  /// something to be under.
  TextRange _visible(TextRange range) {
    final start = min(range.start, text.length);
    final end = min(range.end, text.length);
    if (end > start) return TextRange(start: start, end: end);
    final before = text.substring(0, start).trimRight();
    return before.isEmpty
        ? TextRange(start: 0, end: text.characters.take(1).string.length)
        : TextRange(
            start: before.length - before.characters.last.length,
            end: before.length,
          );
  }
}

/// The color behind the formulas in [child], for one that lies on something
/// else than the well of a field.
class FormulaGround extends InheritedWidget {
  const FormulaGround({required this.color, required super.child, super.key});

  final Color color;

  static Color? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FormulaGround>()?.color;

  @override
  bool updateShouldNotify(FormulaGround oldWidget) => oldWidget.color != color;
}

final class _Painted {
  const _Painted(
    this.reading,
    this.wrong,
    this.composing,
    this.style,
    this.inks,
    this.span,
  );

  final FormulaReading reading;
  final List<TextRange> wrong;
  final TextRange composing;
  final TextStyle? style;
  final FormulaInks inks;
  final TextSpan span;
}
