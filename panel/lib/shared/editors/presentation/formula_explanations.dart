import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The name assistive technology reads for the explanation of a formula.
const formulaExplanationSemanticLabel = "Formula explanation";

/// The text of a formula, with a wavy line under each thing wrong with it.
class FormulaTextController extends TextEditingController {
  FormulaTextController({super.text});

  /// The places to underline, and the text they are in.
  ({String source, List<skir.FormulaTextSpan> spans})? _wrong;

  void _mark(String source, Iterable<skir.FormulaTextProblem> problems) {
    _wrong = (source: source, spans: [for (final it in problems) it.span]);
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    final wrong = _wrong;
    final composes = withComposing && value.isComposingRangeValid;
    // Places in other text say nothing about this one.
    if (composes ||
        wrong == null ||
        wrong.spans.isEmpty ||
        wrong.source != text) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final underlined = (style ?? DefaultTextStyle.of(context).style).copyWith(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: context.colors.danger,
    );
    final spans = [for (final span in wrong.spans) _visible(span, text.length)]
        .sortedBy<num>((span) => span.start);
    final children = <TextSpan>[];
    var from = 0;
    for (final (:start, :end) in spans) {
      if (end <= from) continue;
      final at = max(start, from);
      children
        ..add(TextSpan(text: text.substring(from, at)))
        ..add(TextSpan(text: text.substring(at, end), style: underlined));
      from = end;
    }
    children.add(TextSpan(text: text.substring(from)));
    return TextSpan(style: style, children: children);
  }

  /// Something missing covers no text, so its line stands below the character
  /// at its place, or below the last one.
  static ({int start, int end}) _visible(skir.FormulaTextSpan span, int text) {
    final start = span.start.clamp(0, text);
    final end = span.end.clamp(start, text);
    if (end > start) return (start: start, end: end);
    return start < text
        ? (start: start, end: start + 1)
        : (start: max(0, text - 1), end: text);
  }
}

/// What can be said about the text of one formula field: what is wrong with it,
/// and what stands at the caret or below the mouse.
///
/// It asks once the field has focus or the mouse rests on it, and again after
/// a pause in typing.
final class FormulaExplanations extends ChangeNotifier {
  FormulaExplanations({
    required this.text,
    required this.focus,
    required this.explain,
  }) : _focused = focus.hasFocus {
    text.addListener(_textChanged);
    focus.addListener(_focusChanged);
  }

  static const _quietPeriod = Duration(milliseconds: 300);

  final FormulaTextController text;
  final FocusNode focus;
  FormulaExplainer? explain;

  Timer? _pause;
  Timer? _rest;
  bool _focused;

  /// Identifies the latest question; the answer to any other is dropped.
  var _turn = 0;

  /// The text the latest question was about.
  String? _asked;
  ({String source, skir.FormulaExplanation means})? _answer;

  /// The place to explain, and whether it follows the caret.
  ({int at, bool caret})? _place;

  /// What to say about the asked place, or null when nothing is asked or known.
  FormulaExplanationText? get shown {
    final answer = _answer;
    final place = _place;
    if (answer == null || place == null || answer.source != text.text) {
      return null;
    }
    return FormulaExplanationText._at(place.at, answer.source, answer.means);
  }

  /// Tells the explanation of the text as it is now from every other, when
  /// something in it is wrong that a [FormulaFix] may take away. Null otherwise.
  int? get fixable => switch (_answer) {
    (:final source, :final means)
        when source == text.text && means.problems.any((it) => it.needsInput) =>
      _turn,
    _ => null,
  };

  /// What the author of the text as it is now may not expect of it.
  Iterable<skir.FormulaTextNote> get notes => switch (_answer) {
    (:final source, :final means) when source == text.text => means.notes,
    _ => const [],
  };

  /// Writes the other text of [note] in its place, as if the user typed it, so
  /// it is saved and undone like any other typing.
  void take(skir.FormulaTextNote note) {
    final field = focus.context;
    if (field == null || !notes.contains(note)) return;
    final range = TextRange(start: note.span.start, end: note.span.end);
    Actions.invoke(
      field,
      ReplaceTextIntent(
        text.value.copyWith(
          selection: TextSelection.collapsed(offset: range.end),
        ),
        note.other,
        range,
        SelectionChangedCause.keyboard,
      ),
    );
    focus.requestFocus();
  }

  /// Asks again after the formula came to mean something else, which its text
  /// need not show.
  void refresh() {
    _answer = null;
    _asked = null;
    text._mark(text.text, const []);
    _ask(after: Duration.zero);
    notifyListeners();
  }

  /// Explains what stands at the caret, and at every place it moves to.
  void explainCaret() {
    final selection = text.selection;
    if (!selection.isValid) return;
    _place = (at: selection.extentOffset, caret: true);
    _ask(after: Duration.zero);
    notifyListeners();
  }

  /// The mouse is at [global], or left the field when that is null.
  void hover(Offset? global) {
    final place = _place;
    if (place != null && place.caret) return;
    final at = global == null ? null : _offsetAt(global);
    _rest?.cancel();
    if (at == null) return hide();
    if (place != null) {
      if (place.at == at) return;
      _place = (at: at, caret: false);
      return notifyListeners();
    }
    _rest = Timer(_quietPeriod, () {
      if (!focus.hasFocus) _asked = null;
      _place = (at: at, caret: false);
      _ask(after: Duration.zero);
      notifyListeners();
    });
  }

  void hide() {
    _rest?.cancel();
    if (_place == null) return;
    _place = null;
    notifyListeners();
  }

  /// The place in the text below [global], or null beside the text.
  int? _offsetAt(Offset global) {
    final editable = focus.context
        ?.findAncestorStateOfType<EditableTextState>()
        ?.renderEditable;
    if (editable == null || !editable.attached) return null;
    final local = editable.globalToLocal(global);
    final written = TextSelection(
      baseOffset: 0,
      extentOffset: text.text.length,
    );
    final onText = editable
        .getBoxesForSelection(written)
        .any((box) => box.toRect().contains(local));
    return onText ? editable.getPositionForPoint(global).offset : null;
  }

  void _ask({required Duration after}) {
    if (explain == null || _asked == text.text) return;
    final turn = ++_turn;
    _pause?.cancel();
    _pause = Timer(after, () => unawaited(_read(turn)));
  }

  Future<void> _read(int turn) async {
    final explain = this.explain;
    if (explain == null) return;
    final source = text.text;
    _asked = source;
    skir.FormulaExplanation means;
    try {
      means = await explain(source);
    } on Object {
      // The formula is checked without it once it is saved.
      if (turn == _turn) _asked = null;
      return;
    }
    if (turn != _turn || text.text != source) return;
    _answer = (source: source, means: means);
    text._mark(source, means.problems);
    notifyListeners();
  }

  void _textChanged() {
    final place = _place;
    if (_answer case final answer? when answer.source != text.text) {
      _answer = null;
    }
    if (_asked == text.text) {
      final caret = text.selection.extentOffset;
      if (place == null || !place.caret || place.at == caret) return;
      _place = (at: caret, caret: true);
      return _changed();
    }
    _place = null;
    _asked = null;
    if (focus.hasFocus) _ask(after: _quietPeriod);
    if (place != null) _changed();
  }

  void _focusChanged() {
    // A focus node also tells of changes to its other properties, as it does
    // when the field first rebuilds for a mouse over it.
    if (focus.hasFocus == _focused) return;
    _focused = !_focused;
    if (!_focused) return hide();
    // What the names mean can have changed since the last answer.
    _asked = null;
    _ask(after: _quietPeriod);
  }

  /// Tells of a change in the text, which its field can also take on while it
  /// builds.
  void _changed() {
    final building =
        SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
    if (!building) return notifyListeners();
    final turn = _turn;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (turn == _turn) notifyListeners();
    });
  }

  @override
  void dispose() {
    _turn++;
    _pause?.cancel();
    _rest?.cancel();
    text.removeListener(_textChanged);
    focus.removeListener(_focusChanged);
    super.dispose();
  }
}

/// What is said about one place of a formula: its [problems], or else that
/// [written] gives a [type], which came [from] an entry where one gave it.
final class FormulaExplanationText {
  const FormulaExplanationText._({
    this.problems = const [],
    this.written,
    this.type,
    this.from,
  });

  static FormulaExplanationText? _at(
    int place,
    String source,
    skir.FormulaExplanation means,
  ) {
    bool around(skir.FormulaTextSpan span) =>
        span.start <= place && place <= span.end;
    final problems = [
      for (final problem in means.problems)
        if (around(problem.span)) problem.message,
    ];
    if (problems.isNotEmpty) {
      return FormulaExplanationText._(problems: problems);
    }
    final part = means.parts
        .where((part) => around(part.span) && part.span.end <= source.length)
        .sortedBy<num>((part) => part.span.end - part.span.start)
        .firstOrNull;
    return part == null
        ? null
        : FormulaExplanationText._(
            written: source.substring(part.span.start, part.span.end),
            type: part.type,
            from: part.from,
          );
  }

  final List<String> problems;
  final String? written;
  final String? type;
  final String? from;
}

/// Says what stands at a place of a formula. The mouse passes through, so it
/// never hides the text it rests on.
class FormulaExplanationOverlay extends StatelessWidget {
  const FormulaExplanationOverlay(this.shown, {super.key});

  final FormulaExplanationText shown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final wrong = theme.textTheme.bodyMedium?.copyWith(
      color: context.colors.danger,
    );
    return IgnorePointer(
      child: Material(
        elevation: 1,
        color: context.colors.surfaceRaised,
        shape: context.shapes.mediumShape,
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          label: formulaExplanationSemanticLabel,
          container: true,
          explicitChildNodes: true,
          liveRegion: true,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(context.spacing.space2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final problem in shown.problems)
                  Text(problem, style: wrong),
                if (shown.type case final type?)
                  Text.rich(
                    TextSpan(
                      text: shown.written,
                      children: [TextSpan(text: "  $type", style: quiet)],
                    ),
                  ),
                if (shown.from case final from?)
                  Text("From $from", style: quiet),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
