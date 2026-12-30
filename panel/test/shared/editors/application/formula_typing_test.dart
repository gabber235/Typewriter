import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// A text with its caret at `|`, or with a selection between two of them.
TextEditingValue _at(String marked) {
  final start = marked.indexOf("|");
  final text = marked.replaceAll("|", "");
  final end = marked.lastIndexOf("|");
  return TextEditingValue(
    text: text,
    selection: TextSelection(
      baseOffset: start,
      extentOffset: end == start ? start : end - 1,
    ),
  );
}

String _marked(TextEditingValue value) {
  final TextSelection(:start, :end) = value.selection;
  final closed = start == end
      ? value.text
      : value.text.replaceRange(end, end, "|");
  return closed.replaceRange(start, start, "|");
}

/// What becomes of [marked] once a person types [keys], a key at a time.
String _typed(String marked, String keys) {
  var value = _at(marked);
  for (final key in keys.split("")) {
    final start = value.selection.start;
    value = const FormulaTyping().helped(
      value,
      TextEditingValue(
        text: value.text.replaceRange(start, value.selection.end, key),
        selection: TextSelection.collapsed(offset: start + 1),
      ),
    );
  }
  return _marked(value);
}

String _erased(String marked) {
  final value = _at(marked);
  final at = value.selection.start;
  return _marked(
    const FormulaTyping().helped(
      value,
      TextEditingValue(
        text: value.text.replaceRange(at - 1, at, ""),
        selection: TextSelection.collapsed(offset: at - 1),
      ),
    ),
  );
}

void main() {
  group("typing", () {
    for (final (before, keys, after) in [
      ("round|", "(", "round(|)"),
      ("round|", "(2)", "round(2)|"),
      ("|amount", "(", "(|amount"),
      ("|", '"', '"|"'),
      ("|", '"iron"', '"iron"|'),
      ("|", '""', '""|'),
      ("|", '"""', '"""|'),
      ('"the |"', r"${", r'"the ${|}"'),
      ('"the |"', r"${amount}!", r'"the ${amount}!|"'),
      ('"the |"', "(", '"the (|"'),
      ("// see |", "(", "// see (|"),
      ("|amount + 1|", "(", "(|amount + 1|)"),
      ("|iron|", '"', '"|iron|"'),
      ("f(a|)", ")", "f(a)|"),
      ("(a|", ")", "(a)|"),
      ("list|", "[0]", "list[0]|"),
    ]) {
      test("$keys in $before gives $after", () {
        expect(_typed(before, keys), after);
      });
    }
  });

  group("a new line", () {
    for (final (before, after) in [
      ("let x = 1|", "let x = 1\n|"),
      ("  let x = 1|", "  let x = 1\n  |"),
      ("when (x) {|}", "when (x) {\n  |\n}"),
      ("  f(|)", "  f(\n    |\n  )"),
      ("when (x) {|", "when (x) {\n  |"),
      ("  else ->|", "  else ->\n    |"),
    ]) {
      test("in ${before.replaceAll("\n", "/")} starts where it belongs", () {
        expect(_typed(before, "\n"), after);
      });
    }

    test("that starts with a closing bracket goes back a step", () {
      expect(_typed("when (x) {\n  1 -> 2\n  |", "}"), contains("\n}|"));
    });
  });

  group("erasing", () {
    for (final (before, after) in [
      ("f(|)", "f|"),
      ('"|"', "|"),
      ("f(a|)", "f(|)"),
      ("f((|)", "f((|)".replaceFirst("(|)", "|")),
      ('"(|)"', '"|)"'),
    ]) {
      test("before the caret of $before gives $after", () {
        expect(_erased(before), after);
      });
    }
  });

  test("text that comes in at once stays as it is", () {
    final before = _at("|");
    final pasted = _at("round(|");
    expect(const FormulaTyping().helped(before, pasted), pasted);
  });

  test("lines move right and back together, and keep what is selected", () {
    final value = _at("let x = 1\n|let y = 2\nx + y|");
    final right = const FormulaTyping().indented(value, back: false);
    expect(_marked(right), "let x = 1\n  |let y = 2\n  x + y|");
    expect(
      _marked(const FormulaTyping().indented(right, back: true)),
      _marked(value),
    );
    expect(
      _marked(const FormulaTyping().indented(_at("a|"), back: false)),
      "a  |",
    );
  });

  test("lines become comments and formulas again", () {
    final value = _at("  a |+\n    b|");
    final commented = const FormulaTyping().commented(value);
    expect(commented.text, "  // a +\n  //   b");
    expect(_marked(const FormulaTyping().commented(commented)), _marked(value));
  });

  test("a selection grows from a name to all that is around it", () {
    final reading = FormulaReading.of("a + give(sword, 2 * 3)");
    var selection = const TextSelection.collapsed(offset: 11);
    final parts = <String>[];
    for (var step = 0; step < 5; step++) {
      selection = const FormulaTyping().widened(reading, selection);
      parts.add(selection.textInside(reading.source));
    }
    expect(parts, [
      "sword",
      "sword, 2 * 3",
      "(sword, 2 * 3)",
      "give(sword, 2 * 3)",
      "a + give(sword, 2 * 3)",
    ]);
  });

  test("Enter finishes one whole line, and goes on with anything else", () {
    bool finished(String marked) =>
        const FormulaTyping().isFinishedBy(_at(marked));
    expect(finished("amount * 2|"), isTrue);
    expect(finished("amount * |2"), isFalse);
    expect(finished("amount *|"), isFalse);
    expect(finished("when (x) {|}"), isFalse);
    expect(finished("let x = 1\nx|"), isFalse);
  });

  group("history", () {
    TextEditingValue end(String text) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );

    /// The texts undoing goes through after each of [texts] was there.
    List<String> undone(FormulaHistory history) => [
      for (var value = history.undo(); value != null; value = history.undo())
        value.text,
    ];

    test("undoes a word at a time, and a suggestion by itself", () {
      final history = FormulaHistory(end(""));
      for (final text in ["b", "ba", "base_reward", "base_reward "]) {
        history.add(end(text));
      }
      for (final text in [
        "base_reward +",
        "base_reward + ",
        "base_reward + 1",
      ]) {
        history.add(end(text));
      }
      expect(undone(history), [
        "base_reward + ",
        "base_reward +",
        "base_reward ",
        "base_reward",
        "ba",
        "",
      ]);
      expect(history.redo()?.text, "ba");
      history.add(end("bag"));
      expect(history.canRedo, isFalse);
    });

    test("never takes away what someone else wrote", () {
      final history = FormulaHistory(end("a"))
        ..add(end("ab"))
        ..restart(end("their text"));
      expect(history.undo(), isNull);
    });
  });
}
