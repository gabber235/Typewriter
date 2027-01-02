import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One formula while a person works on it, wherever it is shown.
///
/// The field in the inspector and the large editor show the same session, so
/// the caret, the selection and what can be undone stay as they are from one to
/// the other. It writes every change a person makes, and takes in the ones
/// other people make.
final class FormulaSession extends ChangeNotifier {
  FormulaSession({
    required String source,
    this.grammar = FormulaGrammar.expression,
    skir.TextMarkup? markup,
  }) : text = FormulaTextController(
         text: source,
         grammar: grammar,
         markup: markup,
       ),
       typing = FormulaTyping(grammar) {
    text.selection = TextSelection.collapsed(offset: source.length);
    _last = text.value;
    _observed = source;
    history = FormulaHistory(_last);
    _advise();
    text.addListener(_changed);
  }

  /// How long typing has to pause before the Realm is asked.
  static const _pause = Duration(milliseconds: 300);

  /// How long a person has to rest before something unfinished is wrong.
  static const _rest = Duration(milliseconds: 1500);

  final FormulaGrammar grammar;
  final FormulaTextController text;
  final FormulaTyping typing;
  late final FormulaHistory history;

  /// What can be asked here.
  FormulaHelp get help => _help;
  FormulaHelp _help = const FormulaHelp();
  set help(FormulaHelp help) {
    _help = help;
    if (watcher.value == help.watch) return;
    // It is set while a field draws itself, which may not redraw others.
    scheduleMicrotask(() {
      if (!_disposed) watcher.value = _help.watch;
    });
  }

  /// Who says what the parts give. It is another one when the run that a person
  /// follows moves on.
  final watcher = ValueNotifier<FormulaWatcher?>(null);

  /// Saves the text, or null while a person may only read it.
  ValueChanged<String>? write;

  late TextEditingValue _last;

  /// What the document held last, and what was written since but has not come
  /// back from it yet.
  late String _observed;
  final _own = <String>[];

  Timer? _question;
  Timer? _rested;
  var _busy = false;
  var _helped = false;
  var _turn = 0;
  String? _asked;
  var _disposed = false;

  /// Set while the text changes by something else than a person's typing.
  _Hand? _hand;

  List<skir.FormulaTextProblem> _problems = const [];
  List<skir.FormulaTextPart> _parts = const [];
  List<skir.FormulaTextNote> _notes = const [];
  List<skir.FormulaCompletion> _names = const [];
  List<TextRange> _places = const [];

  FormulaReading get reading => text.reading;

  bool get canWrite => write != null;

  /// The text as the document holds it.
  String get saved => _observed;

  /// Whether the last change was typed, so what helps with typing can open.
  bool get wasTyped => _wasTyped;
  var _wasTyped = false;

  /// Rises whenever the caret went somewhere a person did not put it.
  int get jumps => _jumps;
  var _jumps = 0;

  /// The text of the last answer, and which answer it was.
  ({String source, int turn})? _answer;

  /// The last question before a person first turned to the formula. Nobody
  /// looks for a fix before that, since many formulas can show at once.
  int? _attendedAfter;

  /// Tells the answer about the text as it is now from every other, when
  /// something in it is wrong that a [FormulaFix] may take away. Null otherwise.
  int? get fixable => switch (_answer) {
    (:final source, :final turn)
        when source == text.text &&
            turn > (_attendedAfter ?? turn) &&
            _problems.any((it) => it.needsInput) =>
      turn,
    _ => null,
  };

  /// What a person may not expect of the text as it is now, with what to write
  /// instead. Nothing is wrong with it.
  List<FormulaAdvice> get notes => switch (_answer) {
    (:final source, turn: _) when source == text.text && !_busy => [
      for (final note in _notes)
        FormulaAdvice(
          at: _rangeOf(note.span),
          message: note.message,
          fix: FormulaCorrection(
            "Use ${note.other}",
            at: _rangeOf(note.span),
            insert: note.other,
          ),
        ),
    ],
    _ => const [],
  };

  /// What the Realm says about the parts of the text.
  List<skir.FormulaTextPart> get parts => _parts;

  /// Every name a value can start with here.
  List<skir.FormulaCompletion> get names => _names;

  /// What the whole formula gives, or null while that is not known.
  String? get gives {
    final root = reading.syntax.root;
    return _parts
        .where(
          (part) => part.span.start <= root.start && part.span.end >= root.end,
        )
        .firstOrNull
        ?.type;
  }

  /// What is wrong, without what a person is still busy with.
  List<FormulaAdvice> get advice => _advice;
  List<FormulaAdvice> _advice = const [];

  void _advise() {
    final caret = text.selection.extentOffset;
    final names = [for (final name in _names) name.label];
    _advice = [
      for (final advice in FormulaAdvice.of(reading, realm: _problems))
        if (!_busy && !_helped ||
            caret < 0 ||
            !advice.isBeingWritten(reading, caret))
          _corrected(advice, names),
    ];
    text.underline([for (final advice in _advice) advice.at]);
  }

  /// Whether something [isOpen] that helps to write what stands at the caret,
  /// so a person is still busy there however long they look at it.
  void helpWith({required bool isOpen}) {
    if (_disposed || _helped == isOpen) return;
    _helped = isOpen;
    _advise();
    notifyListeners();
  }

  FormulaAdvice _corrected(FormulaAdvice advice, List<String> names) {
    if (advice.code != "formula_unknown_name") return advice;
    final meant = FormulaAdvice.meant(
      advice.at.textInside(reading.source),
      names,
    );
    if (meant == null) return advice;
    final name = _names.firstWhere((name) => name.label == meant);
    return advice.fixedBy(
      FormulaCorrection(
        "Change it to $meant",
        at: advice.at,
        insert: name.insert,
      ),
    );
  }

  void _changed() {
    final now = text.value;
    if (now == _last) return;
    final before = _last;
    _last = now;
    if (now.text == before.text) {
      if (_hand == null) history.add(now);
      _wasTyped = false;
      if (_places.isNotEmpty && !_isAtPlace(now.selection)) _places = const [];
      _advise();
      return notifyListeners();
    }
    final change = FormulaChange.between(before.text, now.text);
    _problems = [
      for (final problem in _problems)
        if (change.around(_rangeOf(problem.span)) case final at?)
          skir.FormulaTextProblem(
            span: _spanOf(at),
            code: problem.code,
            message: problem.message,
            needsInput: problem.needsInput,
          ),
    ];
    _parts = [
      for (final part in _parts)
        if (change.within(_rangeOf(part.span)) case final at?)
          skir.FormulaTextPart(
            span: _spanOf(at),
            type: part.type,
            from: part.from,
          ),
    ];
    _places = [for (final place in _places) ?change.within(place)];
    _wasTyped = _hand == null;
    if (_hand != _Hand.elsewhere) {
      if (_hand != _Hand.history) history.add(now);
      _own.add(now.text);
      write?.call(now.text);
      _busy = true;
      _rested?.cancel();
      _rested = Timer(_rest, () {
        _busy = false;
        _advise();
        notifyListeners();
      });
    }
    ask();
    _advise();
    notifyListeners();
  }

  static TextRange _rangeOf(skir.FormulaTextSpan span) =>
      TextRange(start: span.start, end: span.end);

  static skir.FormulaTextSpan _spanOf(TextRange range) =>
      skir.FormulaTextSpan(start: range.start, end: range.end);

  /// The document holds [source] now. Text that was written here comes back
  /// later than it was typed, and changes nothing.
  void observe(String source) {
    if (_disposed || source == _observed) return;
    _observed = source;
    final own = _own.indexOf(source);
    if (own >= 0) return _own.removeRange(0, own + 1);
    _own.clear();
    if (source == text.text) return;
    final change = FormulaChange.between(text.text, source);
    int moved(int offset) => offset < change.oldEnd
        ? min(offset, change.newEnd)
        : offset + change.newEnd - change.oldEnd;
    final selection = text.selection;
    _by(
      _Hand.elsewhere,
      TextEditingValue(
        text: source,
        selection: selection.isValid
            ? TextSelection(
                baseOffset: moved(selection.baseOffset),
                extentOffset: moved(selection.extentOffset),
              )
            : TextSelection.collapsed(offset: source.length),
      ),
    );
    history.restart(text.value);
  }

  void _by(_Hand hand, TextEditingValue value) {
    _hand = hand;
    text.value = value;
    _hand = null;
  }

  /// Changes the text to [value] as one step, such as for a suggestion.
  void put(TextEditingValue value) {
    if (!canWrite) return;
    _jumps++;
    _by(_Hand.command, value);
  }

  /// Puts [insert] in the place of [at], with the caret behind it or, when it
  /// has [places] to fill in, on the first of these.
  void replace(
    TextRange at,
    String insert, {
    int? caret,
    List<TextRange> places = const [],
  }) {
    final moved = [
      for (final place in places)
        TextRange(start: at.start + place.start, end: at.start + place.end),
    ];
    final first = moved.firstOrNull;
    put(
      TextEditingValue(
        text: text.text.replaceRange(at.start, at.end, insert),
        selection: first == null
            ? TextSelection.collapsed(
                offset: at.start + (caret ?? insert.length),
              )
            : TextSelection(baseOffset: first.start, extentOffset: first.end),
      ),
    );
    _places = moved;
    notifyListeners();
  }

  /// Types [sign] at the caret, as the keyboard would.
  void type(String sign) {
    final before = text.value;
    final selection = before.selection;
    if (!canWrite || !selection.isValid) return;
    final at = selection.start;
    if (sign == r"${}") {
      return replace(
        TextRange(start: at, end: selection.end),
        r"${}",
        caret: 2,
      );
    }
    _jumps++;
    text.value = typing.helped(
      before,
      TextEditingValue(
        text: before.text.replaceRange(at, selection.end, sign),
        selection: TextSelection.collapsed(offset: at + sign.length),
      ),
    );
  }

  /// Selects [range] and brings it into view.
  void select(TextRange range) {
    _jumps++;
    text.selection = TextSelection(
      baseOffset: range.start,
      extentOffset: range.end,
    );
  }

  void take(FormulaCorrection fix) => replace(fix.at, fix.insert);

  bool get canUndo => canWrite && history.canUndo;
  bool get canRedo => canWrite && history.canRedo;

  void undo() => _step(canUndo ? history.undo() : null);

  void redo() => _step(canRedo ? history.redo() : null);

  void _step(TextEditingValue? value) {
    if (value == null) return;
    _jumps++;
    _by(_Hand.history, value);
    notifyListeners();
  }

  bool _isAtPlace(TextSelection selection) => _places.any(
    (place) => place.start <= selection.start && selection.end <= place.end,
  );

  /// Whether there is a place of an accepted snippet to go to after this one.
  bool get hasPlaces => _nextPlace != null;

  TextRange? get _nextPlace {
    final at = text.selection.end;
    return _places.firstWhereOrNull((place) => place.start > at);
  }

  /// Selects the next place of the snippet that was accepted last.
  void goToNextPlace() {
    final next = _nextPlace;
    if (next == null) return;
    _jumps++;
    text.selection = TextSelection(
      baseOffset: next.start,
      extentOffset: next.end,
    );
  }

  /// A person turned to the formula. What its names mean can have changed since
  /// the last answer.
  void attend() {
    _attendedAfter ??= _turn;
    _asked = null;
    ask();
    unawaited(_readNames());
  }

  Future<void> _readNames() async {
    try {
      final names = await help.complete?.call("", 0);
      if (_disposed || names == null) return;
      _names = [
        for (final name in names)
          if (name.kind != skir.FormulaCompletionKind.keyword) name,
      ];
      _advise();
      notifyListeners();
    } on Object {
      // Without them only the correction of a misspelled name is missing.
      return;
    }
  }

  /// Asks again after the formula came to mean something else, which its text
  /// need not show.
  void refresh() {
    _answer = null;
    _asked = null;
    _problems = const [];
    _advise();
    ask(after: Duration.zero);
    notifyListeners();
  }

  /// Asks what the text means now, after [after].
  void ask({Duration after = _pause}) {
    if (help.explain == null || _asked == text.text) return;
    final turn = ++_turn;
    _question?.cancel();
    _question = Timer(after, () => unawaited(_read(turn)));
  }

  Future<void> _read(int turn) async {
    final source = text.text;
    _asked = source;
    try {
      final answer = await help.explain?.call(source);
      if (turn != _turn || _disposed || answer == null) return;
      _problems = answer.problems.toList();
      _parts = answer.parts.toList();
      _notes = answer.notes.toList();
      _answer = (source: source, turn: turn);
    } on Object {
      // The formula is checked without it once it is saved.
      if (turn == _turn) _asked = null;
      return;
    }
    _advise();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _turn++;
    _question?.cancel();
    _rested?.cancel();
    super.dispose();
    text.dispose();
    watcher.dispose();
  }
}

/// What changes the text, when it is not a person typing in it.
enum _Hand {
  /// Something a person asked for, such as a suggestion.
  command,

  /// Undo or redo, which keep the history themselves.
  history,

  /// Someone else.
  elsewhere,
}
