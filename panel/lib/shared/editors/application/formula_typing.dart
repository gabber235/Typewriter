import "package:typewriter_panel/typewriter_panel.dart";

/// How a formula answers to what a person types, beyond taking it: brackets
/// close themselves, a new line starts where the last one did, and so on.
///
/// It only ever helps with what was just typed at one place, so pasted text and
/// a phone that completes a word come in as they are.
final class FormulaTyping {
  const FormulaTyping([this.grammar = FormulaGrammar.expression]);

  final FormulaGrammar grammar;

  static const _step = "  ";
  static const _closerOf = {"(": ")", "[": "]", "{": "}", '"': '"', "`": "`"};
  static final _space = RegExp(r"^[ \t]*");
  static final _wordAhead = RegExp(r"[\p{L}\p{N}_`]", unicode: true);

  /// [after], which one key made of [before], with the help that goes with it.
  TextEditingValue helped(TextEditingValue before, TextEditingValue after) {
    final selection = before.selection;
    if (!selection.isValid ||
        !after.selection.isCollapsed ||
        after.selection.start < 0) {
      return after;
    }
    final start = selection.start;
    final caret = after.selection.start;
    if (caret == start + 1 &&
        after.text ==
            before.text.replaceRange(start, selection.end, after.text[start])) {
      return _typed(before, after, after.text[start]);
    }
    if (selection.isCollapsed &&
        caret == start - 1 &&
        after.text == before.text.replaceRange(caret, start, "")) {
      return _erased(before, after);
    }
    return after;
  }

  TextEditingValue _typed(
    TextEditingValue before,
    TextEditingValue after,
    String typed,
  ) {
    final text = before.text;
    final selection = before.selection;
    final at = selection.start;
    if (typed == "\n") return _newLine(before);
    final ahead = at < text.length ? text[at] : "";
    if (!_closerOf.containsKey(typed) && !_closerOf.containsValue(typed)) {
      return after;
    }
    final reading = FormulaReading.of(text, grammar: grammar);
    if (!selection.isCollapsed) {
      final closer = _closerOf[typed];
      // What is selected goes between them, and stays selected.
      if (closer == null || reading.isInText(at) && typed != "{") return after;
      return TextEditingValue(
        text: text.replaceRange(
          at,
          selection.end,
          "$typed${selection.textInside(text)}$closer",
        ),
        selection: TextSelection(
          baseOffset: selection.baseOffset + 1,
          extentOffset: selection.extentOffset + 1,
        ),
      );
    }
    if (reading.isInComment(at)) return after;
    if (ahead == typed && _goesOver(reading, typed, at)) {
      return before.copyWith(
        selection: TextSelection.collapsed(offset: at + 1),
        composing: TextRange.empty,
      );
    }
    final closer = _closerOf[typed];
    if (closer == null) return _dedented(after, typed);
    if (reading.isInText(at)) {
      final opensHole = typed == "{" && at > 0 && text[at - 1] == r"$";
      if (!opensHole) return after;
    } else if (typed == closer && at > 0 && text[at - 1] == typed) {
      // A third quote starts a raw text, which has another end.
      return after;
    }
    if (_wordAhead.hasMatch(ahead) || ahead == '"' && typed != "{") {
      return after;
    }
    return TextEditingValue(
      text: after.text.replaceRange(at + 1, at + 1, closer),
      selection: after.selection,
    );
  }

  /// Whether typing the bracket or quote at [at] only moves past the one that
  /// is there, because that one closes what is open.
  bool _goesOver(FormulaReading reading, String typed, int at) {
    if (typed == '"' || typed == "`") {
      return reading.tokens.any(
        (token) =>
            token.problem == null && token.start < at && token.end == at + 1,
      );
    }
    return reading.pairs.any((pair) => pair.close.start == at);
  }

  /// [after], with a `}` that starts its line below the line it closes.
  TextEditingValue _dedented(TextEditingValue after, String typed) {
    final at = after.selection.start;
    final line = after.text.lastIndexOf("\n", max(0, at - 2)) + 1;
    final before = after.text.substring(line, at - 1);
    if (before.isEmpty || !before.endsWith(_step) || before.trim() != "") {
      return after;
    }
    return TextEditingValue(
      text: after.text.replaceRange(line, line + _step.length, ""),
      selection: TextSelection.collapsed(offset: at - _step.length),
    );
  }

  TextEditingValue _newLine(TextEditingValue before) {
    final text = before.text;
    final selection = before.selection;
    final at = selection.start;
    final line = at == 0 ? 0 : text.lastIndexOf("\n", at - 1) + 1;
    final indent = _space.stringMatch(text.substring(line, at))!;
    final head = text.substring(line, at).trimRight();
    final reading = FormulaReading.of(text, grammar: grammar);
    if (reading.isInText(at) || reading.isInComment(at)) {
      return _replaced(before, "\n$indent");
    }
    final opened = RegExp(r"[(\[{]$|->$").hasMatch(head);
    if (!opened) return _replaced(before, "\n$indent");
    final closes = reading.pairs.any(
      (pair) => pair.close.start == selection.end && pair.open.end <= at,
    );
    final inner = "\n$indent$_step";
    return closes
        ? _replaced(before, "$inner\n$indent", caret: inner.length)
        : _replaced(before, inner);
  }

  TextEditingValue _replaced(
    TextEditingValue value,
    String text, {
    int? caret,
  }) => TextEditingValue(
    text: value.text.replaceRange(
      value.selection.start,
      value.selection.end,
      text,
    ),
    selection: TextSelection.collapsed(
      offset: value.selection.start + (caret ?? text.length),
    ),
  );

  /// Erasing the first of an empty pair takes the other one along.
  TextEditingValue _erased(TextEditingValue before, TextEditingValue after) {
    final at = after.selection.start;
    final erased = before.text[at];
    if (at + 1 >= before.text.length ||
        _closerOf[erased] != before.text[at + 1]) {
      return after;
    }
    final reading = FormulaReading.of(before.text, grammar: grammar);
    final isPair = erased == '"' || erased == "`"
        ? reading.tokens.any((it) => it.start == at && it.end == at + 2)
        : reading.pairs.any(
            (pair) => pair.open.end == at + 1 && pair.close.start == at + 1,
          );
    if (!isPair) return after;
    return TextEditingValue(
      text: after.text.replaceRange(at, at + 1, ""),
      selection: after.selection,
    );
  }

  /// Moves the lines of the selection one step to the right, or back.
  TextEditingValue indented(TextEditingValue value, {required bool back}) {
    if (!back && value.selection.isCollapsed) return _replaced(value, _step);
    return _changedLines(value, (line) {
      if (!back) return line.isEmpty ? line : "$_step$line";
      if (line.startsWith(_step)) return line.substring(_step.length);
      return line.trimLeft().length < line.length ? line.substring(1) : line;
    });
  }

  /// Turns the lines of the selection into comments, or back when they all are.
  TextEditingValue commented(TextEditingValue value) {
    final lines = _linesOf(value).lines;
    final written = lines.where((line) => line.trim().isNotEmpty);
    if (written.isEmpty) return value;
    if (written.every((line) => line.trimLeft().startsWith("//"))) {
      return _changedLines(
        value,
        (line) => line.replaceFirst(RegExp("// ?"), ""),
      );
    }
    // They keep their places among each other.
    final column = written
        .map((line) => line.length - line.trimLeft().length)
        .reduce(min);
    return _changedLines(
      value,
      (line) =>
          line.trim().isEmpty ? line : line.replaceRange(column, column, "// "),
    );
  }

  ({int start, int end, List<String> lines}) _linesOf(TextEditingValue value) {
    final TextEditingValue(:text, :selection) = value;
    final start = selection.start == 0
        ? 0
        : text.lastIndexOf("\n", selection.start - 1) + 1;
    // A selection up to the start of a line does not hold that line.
    final last = selection.isCollapsed || text[selection.end - 1] != "\n"
        ? selection.end
        : selection.end - 1;
    final found = text.indexOf("\n", last);
    final end = found < 0 ? text.length : found;
    return (
      start: start,
      end: end,
      lines: text.substring(start, end).split("\n"),
    );
  }

  TextEditingValue _changedLines(
    TextEditingValue value,
    String Function(String line) change,
  ) {
    final (:start, :end, :lines) = _linesOf(value);
    final changed = lines.map(change).toList();

    /// Where [offset] is afterwards: as far from the end of its line as before.
    int moved(int offset) {
      var before = start;
      var after = start;
      for (final (index, line) in lines.indexed) {
        if (offset <= before + line.length) {
          final left = before + line.length - offset;
          return after + max(0, changed[index].length - left);
        }
        before += line.length + 1;
        after += changed[index].length + 1;
      }
      return offset + after - before;
    }

    return TextEditingValue(
      text: value.text.replaceRange(start, end, changed.join("\n")),
      selection: TextSelection(
        baseOffset: moved(value.selection.baseOffset),
        extentOffset: moved(value.selection.extentOffset),
      ),
    );
  }

  /// The next larger part of the text around [selection], such as a name, then
  /// its call, then the whole line.
  TextSelection widened(FormulaReading reading, TextSelection selection) {
    final around =
        [
          for (final token in reading.tokens) (token.start, token.end),
          for (final node in reading.syntax.root.everything)
            (node.start, node.end),
          for (final pair in reading.pairs) ...[
            (pair.open.end, pair.close.start),
            (pair.open.start, pair.close.end),
          ],
          (0, reading.source.length),
        ].where((part) {
          final (start, end) = part;
          return start <= selection.start &&
              end >= selection.end &&
              end - start > selection.end - selection.start;
        });
    if (around.isEmpty) return selection;
    final (start, end) = around.reduce(
      (a, b) => b.$2 - b.$1 < a.$2 - a.$1 ? b : a,
    );
    return TextSelection(baseOffset: start, extentOffset: end);
  }

  /// Whether Enter means that a person is done: the formula is one whole line
  /// and the caret is at its end.
  bool isFinishedBy(TextEditingValue value) =>
      !value.text.contains("\n") &&
      value.selection.isCollapsed &&
      value.selection.end >= value.text.trimRight().length &&
      ParsedFormula(value.text, grammar: grammar).problems.isEmpty;
}
