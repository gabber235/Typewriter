import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What is said about a place of the formula: what is wrong there, or else what
/// it means and what it gives right now.
final class FormulaRemark {
  const FormulaRemark({
    required this.at,
    this.advice = const [],
    this.meaning,
    this.about,
    this.now,
  });

  final TextRange at;
  final List<FormulaAdvice> advice;
  final FormulaMeaning? meaning;

  /// What the function that stands there gives, in the words of its author.
  final String? about;

  /// Its value for the player who is followed.
  final String? now;
}

/// The call the caret is in, with the names and types of what it takes.
final class FormulaCallHint {
  const FormulaCallHint({
    required this.name,
    required this.parameters,
    required this.gives,
    required this.current,
    this.about,
  });

  /// Reads the [detail] of the completion called [name], such as
  /// `(value: Decimal, places: Int) -> Int`. Null when it takes nothing.
  static FormulaCallHint? read(
    String name,
    String? detail,
    FormulaCallPlace place, {
    String? about,
  }) {
    if (detail == null || !detail.startsWith("(")) return null;
    final parameters = <String>[];
    var depth = 0;
    var from = 1;
    for (var at = 0; at < detail.length; at++) {
      final sign = detail[at];
      if (sign == "-" && detail.startsWith("->", at)) {
        at++;
        continue;
      }
      if ("([{<".contains(sign)) depth++;
      if (")]}>".contains(sign)) depth--;
      final ends = depth == 0;
      if (ends || depth == 1 && sign == ",") {
        parameters.add(detail.substring(from, at).trim());
        from = at + 1;
      }
      if (!ends) continue;
      parameters.removeWhere((parameter) => parameter.isEmpty);
      if (parameters.isEmpty) return null;
      final named = place.named == null
          ? -1
          : parameters.indexWhere(
              (parameter) => parameter.startsWith("${place.named}:"),
            );
      return FormulaCallHint(
        name: name,
        parameters: parameters,
        gives: detail.substring(at + 1).replaceFirst("->", "").trim(),
        current: named >= 0 ? named : place.argument,
        about: about,
      );
    }
    return null;
  }

  final String name;
  final List<String> parameters;
  final String gives;

  /// The parameter that is being written, past the last one when there are too
  /// many.
  final int current;

  /// What the function gives, in the words of its author.
  final String? about;
}

/// Follows what a person points at in one field, with the caret or the mouse,
/// and says what stands there.
final class FormulaPointing extends ChangeNotifier {
  FormulaPointing({required this.session, required this.focus}) {
    session.addListener(_changed);
    session.watcher.addListener(_watchAgain);
    focus.addListener(_focusChanged);
    _seen = session.text.value;
    _hadFocus = focus.hasFocus;
  }

  static const _quietPeriod = Duration(milliseconds: 300);

  final FormulaSession session;
  final FocusNode focus;

  late TextEditingValue _seen;
  late bool _hadFocus;
  Timer? _rest;

  /// The place to explain, and whether it follows the caret.
  ({int at, bool caret})? _place;
  ({String source, TextRange at})? _watched;
  ({String source, TextRange at, String? value})? _now;
  ({String source, TextRange at, String? about})? _described;
  ({String source, FormulaCallPlace place, skir.FormulaCompletion? function})?
  _call;
  var _hintClosed = true;
  var _disposed = false;

  /// What to say about the asked place, or null when nothing is asked or known.
  FormulaRemark? get remark {
    final place = _place;
    if (place == null) return null;
    final advice = [
      for (final advice in session.advice)
        if (advice.at.start <= place.at && place.at <= advice.at.end) advice,
    ];
    if (advice.isNotEmpty) {
      return FormulaRemark(at: advice.first.at, advice: advice);
    }
    final meaning = FormulaMeaning.of(
      session.reading,
      place.at,
      parts: session.parts,
    );
    if (meaning == null) return null;
    final asked = (source: session.text.text, at: meaning.at);
    return FormulaRemark(
      at: meaning.at,
      meaning: meaning,
      about: switch (_described) {
        (:final source, :final at, :final about)
            when (source: source, at: at) == asked =>
          about,
        _ => null,
      },
      now: switch (_now) {
        (:final source, :final at, :final value)
            when (source: source, at: at) == asked =>
          value,
        _ => null,
      },
    );
  }

  /// The call that is being written, or null when there is none to help with.
  FormulaCallHint? get hint {
    final call = _call;
    if (_hintClosed || call == null) return null;
    final place = _callAtCaret();
    if (place == null || place.callee != call.place.callee) return null;
    return FormulaCallHint.read(
      place.callee.textInside(session.text.text),
      call.function?.detail,
      place,
      about: call.function?.about,
    );
  }

  /// Where the name of the call of [hint] starts.
  int get hintAt => _call?.place.callee.start ?? 0;

  FormulaCallPlace? _callAtCaret() {
    final selection = session.text.selection;
    return selection.isValid && selection.isCollapsed
        ? session.reading.callAt(selection.extentOffset)
        : null;
  }

  /// Explains what stands at the caret, and at every place it moves to.
  void explainCaret() {
    final selection = session.text.selection;
    if (!selection.isValid) return;
    _go((at: selection.extentOffset, caret: true));
  }

  void _go(({int at, bool caret}) place) {
    _place = place;
    session.ask(after: Duration.zero);
    unawaited(_watch());
    unawaited(_describe());
    notifyListeners();
  }

  /// Asks what the function gives that is pointed at.
  Future<void> _describe() async {
    final meaning = remark?.meaning;
    if (meaning == null || meaning.ink != FormulaInk.function) return;
    final source = session.text.text;
    final at = meaning.at;
    final known = _described;
    if (known != null && known.source == source && known.at == at) return;
    _described = (source: source, at: at, about: null);
    final asked = _described;
    final function = await _functionAt(source, at);
    if (_disposed || _described != asked || function == null) return;
    _described = (source: source, at: at, about: function.about);
    notifyListeners();
  }

  /// What the Realm offers for the function whose name stands at [at], or null
  /// when it knows none.
  Future<skir.FormulaCompletion?> _functionAt(
    String source,
    TextRange at,
  ) async {
    try {
      final offers = await session.help.complete?.call(source, at.end);
      final name = at.textInside(source);
      return offers?.firstWhereOrNull(
        (offer) =>
            offer.label == name &&
            offer.kind == skir.FormulaCompletionKind.function,
      );
    } on Object {
      // A formula can be read and written without it.
      return null;
    }
  }

  void _watchAgain() {
    if (_disposed) return;
    _watched = null;
    if (session.help.watch == null && _now != null) {
      _now = null;
      notifyListeners();
    }
    unawaited(_watch());
  }

  Future<void> _watch() async {
    final watch = session.help.watch;
    final at = remark?.meaning?.at;
    if (watch == null || at == null) return;
    final source = session.text.text;
    if (_watched == (source: source, at: at)) return;
    _watched = (source: source, at: at);
    try {
      final value = await watch(source, at);
      if (_disposed || watch != session.help.watch) return;
      _now = (source: source, at: at, value: value);
      notifyListeners();
    } on Object {
      // What it means is said without it.
      return;
    }
  }

  /// The mouse is at [offset] of the text, or beside it when that is null.
  void hover(int? offset) {
    if (_place?.caret ?? false) return;
    _rest?.cancel();
    if (offset == null) return hide();
    if (_place case final place?) {
      if (place.at != offset) _go((at: offset, caret: false));
      return;
    }
    _rest = Timer(_quietPeriod, () => _go((at: offset, caret: false)));
  }

  void hide() {
    _rest?.cancel();
    if (_place == null) return;
    _place = null;
    notifyListeners();
  }

  void closeHint() {
    if (_hintClosed) return;
    _hintClosed = true;
    notifyListeners();
  }

  void _changed() {
    final now = session.text.value;
    final before = _seen;
    _seen = now;
    if (now.text != before.text) {
      _rest?.cancel();
      _place = null;
      if (focus.hasFocus) _hintClosed = false;
    } else if (now.selection != before.selection) {
      if (_place?.caret ?? false) {
        _place = (at: now.selection.extentOffset, caret: true);
      }
    }
    // What stands there can be known only now.
    unawaited(_watch());
    unawaited(_describe());
    unawaited(_readCall());
    notifyListeners();
  }

  /// Asks what the function takes that the caret is in a call of.
  Future<void> _readCall() async {
    final place = _callAtCaret();
    if (place == null) {
      _call = null;
      _hintClosed = true;
      return;
    }
    if (_hintClosed) return;
    final source = session.text.text;
    final known = _call;
    if (known != null &&
        known.place.callee == place.callee &&
        known.source.startsWith(source.substring(0, place.callee.end))) {
      return;
    }
    _call = (source: source, place: place, function: null);
    final asked = _call;
    final function = await _functionAt(source, place.callee);
    if (_disposed || _call != asked || function == null) return;
    _call = (source: source, place: place, function: function);
    notifyListeners();
  }

  void _focusChanged() {
    final had = _hadFocus;
    _hadFocus = focus.hasFocus;
    // The mouse can point at a field that nobody writes in.
    if (_hadFocus || !had) return;
    _hintClosed = true;
    hide();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _rest?.cancel();
    session.removeListener(_changed);
    session.watcher.removeListener(_watchAgain);
    focus.removeListener(_focusChanged);
    super.dispose();
  }
}
