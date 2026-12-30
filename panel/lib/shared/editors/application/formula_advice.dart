import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A change of the text that takes a problem away, named by what it [does].
final class FormulaCorrection {
  const FormulaCorrection(this.does, {required this.at, required this.insert});

  final String does;

  /// The text it replaces.
  final TextRange at;
  final String insert;
}

/// One thing wrong with a formula, in words for the person who writes it.
final class FormulaAdvice {
  const FormulaAdvice({
    required this.at,
    required this.message,
    this.fix,
    this.code,
  });

  final TextRange at;
  final String message;
  final FormulaCorrection? fix;

  /// The Realm's code of the problem, or null for one of the text itself.
  final String? code;

  FormulaAdvice fixedBy(FormulaCorrection fix) =>
      FormulaAdvice(at: at, message: message, code: code, fix: fix);

  /// Everything wrong with the text of [reading], and with what the Realm says
  /// it means. The Realm reads the text too, and its words for that are left
  /// out.
  static List<FormulaAdvice> of(
    FormulaReading reading, {
    Iterable<skir.FormulaTextProblem> realm = const [],
  }) {
    // An empty formula is unfinished, and nothing in it is wrong.
    if (reading.tokens.isEmpty && reading.syntax.comments.isEmpty) {
      return const [];
    }
    return [
      for (final problem in reading.syntax.problems)
        _ofSyntax(reading, problem),
      for (final problem in realm)
        if (problem.code != "formula_syntax") _ofMeaning(reading, problem),
    ].sortedBy<num>((advice) => advice.at.start);
  }

  static final _missingCloser = RegExp(r"^Expected `([)\]}])`$");

  static FormulaAdvice _ofSyntax(
    FormulaReading reading,
    FormulaSyntaxProblem problem,
  ) {
    final at = TextRange(start: problem.start, end: problem.end);
    FormulaAdvice missing(String closer, String message, int from) =>
        FormulaAdvice(
          at: at,
          message: message,
          fix: FormulaCorrection(
            "Add $closer",
            at: TextRange.collapsed(from),
            insert: closer,
          ),
        );
    final source = reading.source;
    final end = _afterLastWord(reading, problem.start);
    final message = problem.message;
    if (_missingCloser.firstMatch(message) case final match?) {
      final closer = match[1]!;
      return missing(closer, "A `$closer` is missing here", end);
    }
    if (message == "Expected `(` and the condition") {
      return FormulaAdvice(
        at: at,
        message: "The condition of an `if` stands in brackets",
        fix: _bracketed(reading, problem),
      );
    }
    if (message.startsWith("This text is never closed")) {
      return missing(
        source.startsWith('"""', problem.start) ? '"""' : '"',
        "This text has no closing quote",
        problem.end,
      );
    }
    if (message.startsWith("This hole is never closed")) {
      return FormulaAdvice(
        at: at,
        message: "A value in this text has no closing `}`",
      );
    }
    if (message.startsWith("This name is never closed")) {
      return missing("`", "This name has no closing backtick", problem.end);
    }
    if (message.startsWith("This comment is never closed")) {
      return missing("*/", "This comment has no end", problem.end);
    }
    if (message == "Expected a value") {
      return FormulaAdvice(at: at, message: "A value is missing here");
    }
    if (message == "Expected a member name") {
      return FormulaAdvice(at: at, message: "A name is missing after the dot");
    }
    if (message == "Expected the end of the line") {
      return FormulaAdvice(
        at: at,
        message:
            "This does not belong to what stands before it. An operator such "
            "as `+` or a new line may be missing",
      );
    }
    if (message.startsWith("Expected `:` and the value when")) {
      return FormulaAdvice(
        at: at,
        message: "After `?` and its value comes `:` and the other value",
        fix: FormulaCorrection(
          "Add the other value",
          at: TextRange.collapsed(end),
          insert: " : ",
        ),
      );
    }
    final what = message.replaceFirst("Expected ", "");
    return FormulaAdvice(
      at: at,
      message: what == message
          ? message
          : what.contains(", found ")
          ? "${_capital(what.split(", found ").first)} belongs here, and not "
                "${what.split(", found ").last}"
          : "${_capital(what)} is missing here",
    );
  }

  /// Where the last word before [at] ends, before the spaces, the line ends and
  /// the comments that follow it.
  static int _afterLastWord(FormulaReading reading, int at) {
    final end = reading.source.substring(0, at).trimRight().length;
    final comment = reading.syntax.comments.firstWhereOrNull(
      (comment) => comment.start < end && end <= comment.end,
    );
    return comment == null ? end : _afterLastWord(reading, comment.start);
  }

  /// Puts brackets around what stands between an `if` and its `{`.
  static FormulaCorrection? _bracketed(
    FormulaReading reading,
    FormulaSyntaxProblem problem,
  ) {
    final word = reading.tokens.lastWhereOrNull(
      (token) =>
          token.kind == FormulaTokenKind.ifWord && token.start <= problem.start,
    );
    if (word == null) return null;
    final open = reading.tokens.firstWhereOrNull(
      (token) =>
          token.start >= word.end && token.kind == FormulaTokenKind.leftBrace,
    );
    if (open == null) return null;
    final condition = reading.source.substring(word.end, open.start);
    return condition.trim().isEmpty || condition.contains("\n")
        ? null
        : FormulaCorrection(
            "Add the brackets",
            at: TextRange(start: word.end, end: open.start),
            insert: " (${condition.trim()}) ",
          );
  }

  static FormulaAdvice _ofMeaning(
    FormulaReading reading,
    skir.FormulaTextProblem problem,
  ) {
    final at = TextRange(start: problem.span.start, end: problem.span.end);
    final code = problem.code;
    return FormulaAdvice(
      at: at,
      message: problem.message,
      code: code,
      fix: switch (code) {
        "formula_nullable_read" => _throughNull(reading, at.end),
        "formula_if_needs_else" => FormulaCorrection(
          "Add an else",
          at: TextRange.collapsed(at.end),
          insert: " else ",
        ),
        _ => null,
      },
    );
  }

  /// Reads a member of what may be null with `?.`.
  static FormulaCorrection? _throughNull(FormulaReading reading, int end) {
    final dot = reading.tokens.firstWhereOrNull(
      (token) => token.start >= end && token.kind == FormulaTokenKind.dot,
    );
    return dot == null || reading.source.substring(end, dot.start).trim() != ""
        ? null
        : FormulaCorrection(
            "Read it with ?.",
            at: TextRange(start: dot.start, end: dot.end),
            insert: "?.",
          );
  }

  /// Whether a person with the caret at [caret] is still busy writing where
  /// this is wrong, so it is too early to say so.
  bool isBeingWritten(FormulaReading reading, int caret) {
    if (at.start <= caret && caret <= at.end && at.end - at.start < 200) {
      return true;
    }
    // Something missing further on, with only spaces and brackets between.
    return at.start >= caret &&
        RegExp(r"^[\s)\]}]*$")
            .hasMatch(reading.source.substring(caret, at.start));
  }

  /// The one of [names] that [written] was probably meant to be, or null when
  /// none comes near.
  static String? meant(String written, Iterable<String> names) {
    final word = written.toLowerCase();
    final most = word.length <= 4 ? 1 : 2;
    String? best;
    var distance = most + 1;
    for (final name in names) {
      final other = name.toLowerCase();
      final apart = (other.length - word.length).abs() > most
          ? distance
          : _distance(word, other);
      if (apart < distance && name != written) {
        distance = apart;
        best = name;
      }
    }
    return best;
  }

  /// How many letters to add, drop, change or swap to get from [a] to [b].
  static int _distance(String a, String b) {
    var beforeLast = List.filled(b.length + 1, 0);
    var last = [for (var at = 0; at <= b.length; at++) at];
    for (var i = 1; i <= a.length; i++) {
      final row = List.filled(b.length + 1, i);
      for (var j = 1; j <= b.length; j++) {
        final same = a[i - 1] == b[j - 1];
        row[j] = min(
          min(row[j - 1], last[j]) + 1,
          last[j - 1] + (same ? 0 : 1),
        );
        if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
          row[j] = min(row[j], beforeLast[j - 2] + 1);
        }
      }
      beforeLast = last;
      last = row;
    }
    return last[b.length];
  }

  static String _capital(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}
