import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One thing to write at the caret.
final class FormulaSuggestion {
  const FormulaSuggestion._({
    required this.label,
    required this.ink,
    required this.at,
    required this.insert,
    this.type,
    this.about,
    this.example,
    this.caret,
    this.places = const [],
  });

  /// [after] is what follows the place in the text it goes into.
  factory FormulaSuggestion.of(
    skir.FormulaCompletion entry, {
    required String after,
  }) {
    final at = TextRange(start: entry.replace.start, end: entry.replace.end);
    final detail = entry.detail;
    // Something to call gets its brackets, with the caret between them.
    final calls =
        entry.kind == skir.FormulaCompletionKind.function &&
        (detail?.startsWith("(") ?? false) &&
        !after.startsWith("(");
    return FormulaSuggestion._(
      label: entry.label,
      ink: switch (entry.kind) {
        skir.FormulaCompletionKind.function => FormulaInk.function,
        skir.FormulaCompletionKind.type => FormulaInk.type,
        skir.FormulaCompletionKind.keyword => FormulaInk.keyword,
        skir.FormulaCompletionKind.local => FormulaInk.local,
        _ => FormulaInk.name,
      },
      at: at,
      insert: calls ? "${entry.insert}()" : entry.insert,
      caret: calls ? entry.insert.length + 1 : null,
      type: detail,
      about: entry.about ?? formulaWords[entry.label],
    );
  }

  factory FormulaSuggestion.snippet(FormulaSnippet snippet, TextRange at) {
    final (:text, :places) = snippet.written;
    return FormulaSuggestion._(
      label: snippet.label,
      ink: FormulaInk.keyword,
      at: at,
      insert: text,
      about: snippet.about,
      example: text.trimRight(),
      places: places,
    );
  }

  final String label;
  final FormulaInk ink;

  /// What it takes the place of.
  final TextRange at;
  final String insert;

  /// The type of what it writes, or what a function takes and gives.
  final String? type;
  final String? about;
  final String? example;

  /// Whether it is something to call, so [type] says what it takes.
  bool get isCall => type?.startsWith("(") ?? false;

  /// What a row of the list has no room for: all a function takes, or the whole
  /// of a long name. Null when the row says it all.
  String? get headline => isCall
      ? "$label$type"
      : label.length > 20
      ? label
      : null;

  /// Where the caret goes in [insert], or null for its end.
  final int? caret;

  /// What is left to fill in, in [insert].
  final List<TextRange> places;

  /// Whether [source] already says this.
  bool isWrittenIn(String source) =>
      at.end <= source.length && at.textInside(source) == insert;

  /// Whether [typed] begins this or the name after its dot. The dot before a
  /// member is part of what is replaced where it becomes a safe read.
  bool _spells(String typed) {
    final word = typed.replaceFirst(RegExp(r"^\."), "").toLowerCase();
    final name = label.toLowerCase();
    return name.startsWith(word) || name.split(".").last.startsWith(word);
  }

  FormulaSuggestion _stretched(int length) => FormulaSuggestion._(
    label: label,
    ink: ink,
    at: TextRange(start: at.start, end: at.end + length),
    insert: insert,
    type: type,
    about: about,
    example: example,
    caret: caret,
    places: places,
  );
}

/// What can be written at the caret of one field, from asking for it to writing
/// it.
///
/// It opens by itself while a name is typed, and closes with everything else a
/// person does.
final class FormulaSuggestions extends ChangeNotifier {
  FormulaSuggestions({required this.session, required this.focus}) {
    session.addListener(_changed);
    focus.addListener(_focusChanged);
    _seen = session.text.value;
  }

  /// How long typing has to pause before the next question.
  static const _quietPeriod = Duration(milliseconds: 120);

  static final _opens = RegExp(r"([\p{L}\p{N}_.]|\$\{)$", unicode: true);
  static final _number = RegExp(r"(^|[^\p{L}\p{N}_])[\d.]+$", unicode: true);
  static final _word = RegExp(r"[\p{L}_][\p{L}\p{N}_]*$", unicode: true);

  final FormulaSession session;
  final FocusNode focus;

  late TextEditingValue _seen;
  Timer? _pause;

  /// Identifies the latest question; the answer to any other is dropped.
  var _turn = 0;
  _Answer? _answer;

  /// The entry the person moved to; null until they moved.
  int? _moved;

  /// What can be written where the caret is now, the best first.
  List<FormulaSuggestion> get offered =>
      _answer?.offeredIn(session.text.value) ?? const [];

  bool get isOpen => offered.isNotEmpty;

  /// The entry that Enter writes, or null when the caret's word already is
  /// one of the entries and the person did not move to another.
  int? get highlighted {
    final offered = this.offered;
    if (offered.isEmpty) return null;
    if (_moved case final at?) return at.clamp(0, offered.length - 1);
    final source = session.text.text;
    return offered.any((entry) => entry.isWrittenIn(source)) ? null : 0;
  }

  void _changed() {
    final now = session.text.value;
    final before = _seen;
    if (now == before) return;
    _seen = now;
    if (now.text == before.text || !session.wasTyped || !focus.hasFocus) {
      if (_answer != null && !isOpen) close();
      return notifyListeners();
    }
    _moved = null;
    final caret = now.selection;
    final written = caret.isValid && caret.isCollapsed
        ? now.text.substring(0, caret.extentOffset)
        : "";
    if (!_opens.hasMatch(written) || _number.hasMatch(written)) return close();
    if (session.reading.isInText(caret.extentOffset) ||
        session.reading.isInComment(caret.extentOffset)) {
      return close();
    }
    _ask(after: _quietPeriod);
    notifyListeners();
  }

  /// Opens the list where the caret is.
  void ask() => _ask(after: Duration.zero);

  void _ask({required Duration after}) {
    final turn = ++_turn;
    _pause?.cancel();
    _pause = Timer(after, () => unawaited(_read(turn)));
  }

  Future<void> _read(int turn) async {
    final asked = session.text.value;
    final complete = session.help.complete;
    if (!asked.selection.isValid || complete == null) return;
    List<skir.FormulaCompletion> entries;
    try {
      entries = await complete(asked.text, asked.selection.extentOffset);
    } on Object {
      // Suggestions only help to write; the formula is checked without them.
      entries = const [];
    }
    if (turn != _turn) return;
    final offers = _merged(asked, entries);
    final finished =
        offers.length == 1 && offers.single.isWrittenIn(asked.text);
    _answer = _Answer(asked, finished ? const [] : offers);
    notifyListeners();
  }

  /// What the Realm offers together with the snippets. One that starts with a
  /// word the Realm offers takes the place of that word.
  List<FormulaSuggestion> _merged(
    TextEditingValue asked,
    List<skir.FormulaCompletion> entries,
  ) {
    final caret = asked.selection.extentOffset;
    final before = asked.text.substring(0, caret);
    final word = _word.stringMatch(before) ?? "";
    final at = TextRange(start: caret - word.length, end: caret);
    final fits =
        !before.substring(0, at.start).trimRight().endsWith(".") &&
        session.grammar != FormulaGrammar.type &&
        !session.reading.isInText(caret) &&
        !session.reading.isInComment(caret);
    final snippets = fits
        ? [
            for (final snippet in FormulaSnippet.matching(word))
              if (!snippet.startsLine || _startsLine(before, at.start)) snippet,
          ]
        : const <FormulaSnippet>[];
    final replaced = {for (final snippet in snippets) snippet.words.first};
    return [
      for (final entry in entries)
        if (entry.kind != skir.FormulaCompletionKind.keyword ||
            !replaced.contains(entry.label))
          FormulaSuggestion.of(
            entry,
            after: asked.text.substring(entry.replace.end),
          ),
      for (final snippet in snippets) FormulaSuggestion.snippet(snippet, at),
    ];
  }

  static bool _startsLine(String text, int at) {
    final line = text.substring(0, at).split(RegExp(r"[\n{]")).last;
    return line.trim().isEmpty;
  }

  void highlight(int index) {
    if (_moved == index) return;
    _moved = index;
    notifyListeners();
  }

  void move(int step) {
    final count = offered.length;
    if (count == 0) return;
    final from = highlighted ?? (step > 0 ? -1 : 0);
    highlight((from + step) % count);
  }

  void acceptHighlighted() {
    if (highlighted case final index?) accept(offered[index]);
  }

  void accept(FormulaSuggestion entry) {
    close();
    session.replace(
      entry.at,
      entry.insert,
      caret: entry.caret,
      places: entry.places,
    );
  }

  void close() {
    _turn++;
    _pause?.cancel();
    _moved = null;
    if (_answer == null) return;
    _answer = null;
    notifyListeners();
  }

  void _focusChanged() {
    if (!focus.hasFocus) close();
  }

  @override
  void dispose() {
    _turn++;
    _pause?.cancel();
    session.removeListener(_changed);
    focus.removeListener(_focusChanged);
    super.dispose();
  }
}

/// The [entries] that can be written in the text and at the caret of [asked].
final class _Answer {
  const _Answer(this.asked, this.entries);

  static final _name = RegExp(r"^[\p{L}\p{N}_]+$", unicode: true);

  final TextEditingValue asked;
  final List<FormulaSuggestion> entries;

  /// The entries that still fit [now]: all of them in the same text, and those
  /// the word goes on to spell after more of it was typed. Any other change
  /// needs a new answer.
  List<FormulaSuggestion> offeredIn(TextEditingValue now) {
    if (!now.selection.isValid || !now.selection.isCollapsed) return const [];
    final from = asked.selection.extentOffset;
    final caret = now.selection.extentOffset;
    if (caret == from && now.text == asked.text) return entries;
    if (caret <= from) return const [];
    final added = now.text.substring(from, caret);
    if (!_name.hasMatch(added) ||
        now.text != asked.text.replaceRange(from, from, added)) {
      return const [];
    }
    return [
      for (final entry in entries)
        if (entry._spells(now.text.substring(entry.at.start, caret)))
          entry._stretched(added.length),
    ];
  }
}
