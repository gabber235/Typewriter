import "package:typewriter_panel/typewriter_panel.dart";

/// What a person did to one formula, so each thing can be undone by itself.
///
/// A word typed in one go is one step, and so is an accepted suggestion, a
/// pasted text or a moved line. The history belongs to the formula and not to
/// the field that shows it, so it goes along into the large editor and back.
final class FormulaHistory {
  FormulaHistory(this._now);

  static const _mostSteps = 200;

  final _before = <TextEditingValue>[];
  final _after = <TextEditingValue>[];
  TextEditingValue _now;
  _Stroke? _stroke;

  bool get canUndo => _before.isNotEmpty;
  bool get canRedo => _after.isNotEmpty;

  /// The formula became [value]. Only the caret moved when the text is equal,
  /// which ends a word.
  void add(TextEditingValue value) {
    if (value.text == _now.text) {
      if (value.selection != _now.selection) _stroke = null;
      _now = value;
      return;
    }
    final stroke = _Stroke.between(_now, value);
    if (stroke == null || !stroke.continues(_stroke)) {
      _before.add(_now);
      if (_before.length > _mostSteps) _before.removeAt(0);
    }
    _stroke = stroke;
    _after.clear();
    _now = value;
  }

  /// Someone else changed the formula to [value]. Undoing would take away what
  /// they did, so it starts over from there.
  void restart(TextEditingValue value) {
    _before.clear();
    _after.clear();
    _stroke = null;
    _now = value;
  }

  TextEditingValue? undo() => _step(_before, _after);

  TextEditingValue? redo() => _step(_after, _before);

  TextEditingValue? _step(
    List<TextEditingValue> from,
    List<TextEditingValue> to,
  ) {
    if (from.isEmpty) return null;
    to.add(_now);
    _stroke = null;
    return _now = from.removeLast().copyWith(composing: TextRange.empty);
  }
}

/// One letter that was typed or erased.
final class _Stroke {
  const _Stroke(this.at, {required this.erases, required this.ends});

  /// Where the caret is after it.
  final int at;
  final bool erases;

  /// Whether a word ends with it.
  final bool ends;

  static final _inWord = RegExp(r"[\p{L}\p{N}_]", unicode: true);

  static _Stroke? between(TextEditingValue before, TextEditingValue after) {
    if (!before.selection.isCollapsed || !after.selection.isCollapsed) {
      return null;
    }
    final from = before.selection.start;
    final to = after.selection.start;
    if (from < 0 || to < 0) return null;
    if (to == from + 1 && after.text.length == before.text.length + 1) {
      return _Stroke(
        to,
        erases: false,
        ends: !_inWord.hasMatch(after.text[from]),
      );
    }
    if (to == from - 1 && after.text.length == before.text.length - 1) {
      return _Stroke(to, erases: true, ends: false);
    }
    return null;
  }

  bool continues(_Stroke? last) =>
      last != null &&
      last.erases == erases &&
      !last.ends &&
      last.at == (erases ? at + 1 : at - 1);
}
