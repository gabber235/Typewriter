import "package:typewriter_panel/typewriter_panel.dart";

/// The kinds of token a formula is made of, named as the Realm names them.
enum FormulaTokenKind {
  identifier,
  integer,
  decimal,
  text,
  newline,
  end,
  unknown,

  leftParen("("),
  rightParen(")"),
  leftBracket("["),
  rightBracket("]"),
  leftBrace("{"),
  rightBrace("}"),
  comma(","),
  colon(":"),
  semicolon(";"),
  dot("."),
  safeDot("?."),
  elvis("?:"),
  question("?"),
  range(".."),
  arrow("->"),
  plus("+"),
  minus("-"),
  star("*"),
  slash("/"),
  percent("%"),
  less("<"),
  lessOrEqual("<="),
  greater(">"),
  greaterOrEqual(">="),
  equalEqual("=="),
  notEqual("!="),
  bang("!"),
  andAnd("&&"),
  orOr("||"),
  assign("="),
  plusAssign("+="),
  minusAssign("-="),
  timesAssign("*="),
  divideAssign("/="),
  questionAssign("?="),
  notIn,
  notIs,
  safeAs,

  let(null, "let"),
  ifWord(null, "if"),
  elseWord(null, "else"),
  when(null, "when"),
  isWord(null, "is"),
  inWord(null, "in"),
  asWord(null, "as"),
  and(null, "and"),
  or(null, "or"),
  not(null, "not"),
  trueWord(null, "true"),
  falseWord(null, "false"),
  nullWord(null, "null");

  const FormulaTokenKind([this.symbol, this.keyword]);

  /// The signs it is always written as, or null when its text differs.
  final String? symbol;

  /// The word it is always written as, or null when it is no keyword.
  final String? keyword;

  static final keywords = {for (final kind in values) ?kind.keyword: kind};

  /// Longest first, so `?.` wins over `?`.
  static final symbols = [
    for (final kind in values)
      if (kind.symbol != null) kind,
  ].sortedBy<num>((kind) => -kind.symbol!.length);

  static const openers = {leftParen, leftBracket, leftBrace};
  static const closers = {rightParen, rightBracket, rightBrace};

  /// The bracket that closes this one, or null when it opens nothing.
  FormulaTokenKind? get closer => switch (this) {
    leftParen => rightParen,
    leftBracket => rightBracket,
    leftBrace => rightBrace,
    _ => null,
  };
}

/// One token from [start] up to [end], counted in UTF-16 units.
///
/// [text] is a name without its backticks or a number without its underscores.
/// A string has its text and holes as [pieces].
final class FormulaToken {
  const FormulaToken(
    this.kind,
    this.start,
    this.end, {
    this.text = "",
    this.pieces = const [],
    this.problem,
  });

  final FormulaTokenKind kind;
  final int start;
  final int end;
  final String text;
  final List<FormulaStringPiece> pieces;

  /// What is wrong with it, reported when the parser takes it.
  final String? problem;
}

/// A part of a string.
sealed class FormulaStringPiece {
  const FormulaStringPiece(this.start, this.end);

  final int start;
  final int end;
}

/// Written text of a string, with its escapes read.
final class FormulaChars extends FormulaStringPiece {
  const FormulaChars(this.text, super.start, super.end);

  final String text;
}

/// `$name` or `${...}`, with the [tokens] inside, the last of which is an end.
final class FormulaHole extends FormulaStringPiece {
  const FormulaHole(this.tokens, this.format, super.start, super.end);

  final List<FormulaToken> tokens;

  /// The text after a top level `:`, or null without one.
  final String? format;
}

/// Something wrong with the text itself, whatever its names mean.
final class FormulaSyntaxProblem {
  const FormulaSyntaxProblem(this.start, this.end, this.message);

  final int start;
  final int end;
  final String message;
}

/// Splits the text of a formula into tokens, as `Lexer.kt` of the Realm does.
///
/// The shared cases in `formula_syntax_conformance.json` keep the two equal. It
/// never throws: what is no token is one with a problem.
final class FormulaLexer {
  FormulaLexer(this.source);

  final String source;

  /// Problems that belong to no token, such as a comment that never closes.
  final problems = <FormulaSyntaxProblem>[];

  /// Where the comments are, which are no tokens.
  final comments = <({int start, int end})>[];

  /// Where a string escapes a character, such as `\n`.
  final escapes = <({int start, int end})>[];

  /// Holes nest no deeper than this, as in the Realm.
  static const _maximumHoles = 64;

  static const _unclosedText = 'This text is never closed with "';
  static const _unclosedHole = "This hole is never closed with }";

  static const _escaped = {
    "n": "\n",
    "t": "\t",
    "r": "\r",
    "b": "\b",
    '"': '"',
    "'": "'",
    r"\": r"\",
    r"$": r"$",
  };

  static final _nameStart = RegExp(r"[\p{L}_]", unicode: true);
  static final _namePart = RegExp(r"[\p{L}\p{Nd}_]*", unicode: true);
  static final _digits = RegExp("[0-9_]*");
  static final _exponent = RegExp("[eE][+-]?[0-9]");
  static final _hexadecimal = RegExp(r"^[0-9a-fA-F]{4}$");
  static final _plainName = RegExp(r"^[\p{L}_][\p{L}\p{Nd}_]*$", unicode: true);
  static final _largestInteger = BigInt.parse("9223372036854775807");
  static final _largestExponent = BigInt.from(2147483647);

  var _position = 0;
  var _holeDepth = 0;

  /// [name] as a formula writes it: bare when that reads back as one name, and
  /// between backticks otherwise.
  static String writtenName(String name) =>
      _plainName.hasMatch(name) && !FormulaTokenKind.keywords.containsKey(name)
      ? name
      : "`$name`";

  List<FormulaToken> tokens() {
    final tokens = <FormulaToken>[];
    while (true) {
      final token = _next();
      tokens.add(token);
      if (token.kind == FormulaTokenKind.end) return tokens;
    }
  }

  bool get _atEnd => _position >= source.length;
  bool _startsWith(String text) => source.startsWith(text, _position);
  String? _at(int position) =>
      position < source.length ? source[position] : null;
  bool _nameStartsAt(int position) =>
      position < source.length &&
      _nameStart.matchAsPrefix(source, position) != null;

  static bool _isDigit(String? char) =>
      char != null && char.compareTo("0") >= 0 && char.compareTo("9") <= 0;

  FormulaToken _next() {
    _skipSpaceAndComments();
    final start = _position;
    if (_atEnd) return FormulaToken(FormulaTokenKind.end, start, start);
    final char = source[start];
    return switch (char) {
      "\n" => FormulaToken(FormulaTokenKind.newline, start, ++_position),
      '"' => _startsWith('"""') ? _rawString() : _templateString(),
      "`" => _quotedName(),
      _ when _isDigit(char) => _number(),
      _ when _nameStartsAt(start) => _word(),
      _ => _negatedWord() ?? _symbol(),
    };
  }

  void _skipSpaceAndComments() {
    while (!_atEnd) {
      final char = source[_position];
      if (char == " " || char == "\t" || char == "\r") {
        _position++;
      } else if (_startsWith("//")) {
        final start = _position;
        final end = source.indexOf("\n", _position);
        _position = end < 0 ? source.length : end;
        comments.add((start: start, end: _position));
      } else if (_startsWith("/*")) {
        _skipBlockComment();
      } else {
        return;
      }
    }
  }

  /// Block comments nest, as in Kotlin.
  void _skipBlockComment() {
    final start = _position;
    var depth = 0;
    while (!_atEnd) {
      if (_startsWith("/*")) {
        depth++;
        _position += 2;
      } else if (_startsWith("*/")) {
        depth--;
        _position += 2;
      } else {
        _position++;
      }
      if (depth == 0) break;
    }
    comments.add((start: start, end: _position));
    if (depth > 0) {
      problems.add(
        FormulaSyntaxProblem(
          start,
          _position,
          "This comment is never closed with */",
        ),
      );
    }
  }

  FormulaToken _symbol() {
    final start = _position;
    final kind = FormulaTokenKind.symbols.firstWhereOrNull(
      (kind) => _startsWith(kind.symbol!),
    );
    if (kind == null) {
      final rune = source.substring(start).runes.first;
      _position += rune > 0xffff ? 2 : 1;
      return FormulaToken(
        FormulaTokenKind.unknown,
        start,
        _position,
        problem:
            "`${source.substring(start, _position)}` is not part of a formula",
      );
    }
    _position += kind.symbol!.length;
    return FormulaToken(kind, start, _position, text: kind.symbol!);
  }

  /// `!in` and `!is` are one token when the word ends there.
  FormulaToken? _negatedWord() {
    final kind = _startsWith("!in")
        ? FormulaTokenKind.notIn
        : _startsWith("!is")
        ? FormulaTokenKind.notIs
        : null;
    final start = _position;
    final end = start + 3;
    if (kind == null || _namePart.matchAsPrefix(source, end)!.end > end) {
      return null;
    }
    _position = end;
    return FormulaToken(kind, start, end, text: source.substring(start, end));
  }

  FormulaToken _word() {
    final start = _position;
    _position = _namePart.matchAsPrefix(source, start)!.end;
    final text = source.substring(start, _position);
    if (text == "as" &&
        _startsWith("?") &&
        !_startsWith("?.") &&
        !_startsWith("?:")) {
      _position++;
      return FormulaToken(
        FormulaTokenKind.safeAs,
        start,
        _position,
        text: "as?",
      );
    }
    return FormulaToken(
      FormulaTokenKind.keywords[text] ?? FormulaTokenKind.identifier,
      start,
      _position,
      text: text,
    );
  }

  FormulaToken _quotedName() {
    final start = _position++;
    while (!_atEnd && source[_position] != "`" && source[_position] != "\n") {
      _position++;
    }
    final text = source.substring(start + 1, _position);
    final closed = _startsWith("`");
    if (closed) _position++;
    return FormulaToken(
      FormulaTokenKind.identifier,
      start,
      _position,
      text: text,
      problem: !closed
          ? "This name is never closed with `"
          : text.isEmpty
          ? "A name between backticks needs at least one character"
          : null,
    );
  }

  FormulaToken _number() {
    final start = _position;
    _skipDigits();
    var decimal = false;
    // `.5` after the digits; `1..5` and `5.seconds` keep their dot.
    if (_startsWith(".") && _isDigit(_at(_position + 1))) {
      _position++;
      _skipDigits();
      decimal = true;
    }
    String? exponent;
    if (_exponent.matchAsPrefix(source, _position) case final match?) {
      final from = _position + 1;
      _position = match.end;
      _skipDigits();
      exponent = source.substring(from, _position).replaceAll("_", "");
    }
    final text = source.substring(start, _position).replaceAll("_", "");
    if (exponent != null || decimal) {
      return FormulaToken(
        FormulaTokenKind.decimal,
        start,
        _position,
        text: text,
        problem: _isTooLarge(text, exponent)
            ? "This exponent is too large"
            : null,
      );
    }
    return FormulaToken(
      FormulaTokenKind.integer,
      start,
      _position,
      text: text,
      problem: BigInt.parse(text) > _largestInteger
          ? "This number is too large"
          : null,
    );
  }

  /// Whether no Decimal of the Realm holds [text], which counts the digits
  /// after the dot and the exponent in 32 bits.
  static bool _isTooLarge(String text, String? exponent) {
    if (exponent == null) return false;
    final dot = text.indexOf(".");
    final fraction = dot < 0 ? 0 : text.toLowerCase().indexOf("e") - dot - 1;
    final written = BigInt.parse(exponent);
    final scale = BigInt.from(fraction) - written;
    return written.abs() > _largestExponent ||
        scale > _largestExponent ||
        scale < -_largestExponent - BigInt.one;
  }

  void _skipDigits() =>
      _position = _digits.matchAsPrefix(source, _position)!.end;

  /// `"""..."""` holds its text as written: no escapes and no holes.
  FormulaToken _rawString() {
    final start = _position;
    final from = start + 3;
    final close = source.indexOf('"""', from);
    final to = close < 0 ? source.length : close;
    _position = close < 0 ? to : close + 3;
    return FormulaToken(
      FormulaTokenKind.text,
      start,
      _position,
      pieces: [FormulaChars(source.substring(from, to), from, to)],
      problem: close < 0 ? _unclosedText : null,
    );
  }

  FormulaToken _templateString() {
    final start = _position++;
    final pieces = <FormulaStringPiece>[];
    final chars = StringBuffer();
    var charsStart = _position;
    String? problem;

    void flush() {
      if (chars.isNotEmpty) {
        pieces.add(FormulaChars(chars.toString(), charsStart, _position));
      }
      chars.clear();
    }

    FormulaToken token(String? problem) {
      flush();
      return FormulaToken(
        FormulaTokenKind.text,
        start,
        _position,
        pieces: pieces,
        problem: problem,
      );
    }

    while (true) {
      final char = _at(_position);
      if (char == null || char == "\n") return token(problem ?? _unclosedText);
      if (char == '"') {
        flush();
        _position++;
        return token(problem);
      }
      if (char == r"\") {
        problem = _escape(chars) ?? problem;
      } else if (char == r"$" && _holeFollows) {
        flush();
        final (hole, unclosed) = _hole();
        pieces.add(hole);
        charsStart = _position;
        if (unclosed != null) return token(unclosed);
      } else {
        chars.write(char);
        _position++;
      }
    }
  }

  bool get _holeFollows =>
      _at(_position + 1) == "{" || _nameStartsAt(_position + 1);

  /// Reads one escape into [chars] and returns what is wrong with it.
  String? _escape(StringBuffer chars) {
    final start = _position;
    final next = _at(start + 1);
    if (_escaped[next] case final simple?) {
      chars.write(simple);
      _position += 2;
      escapes.add((start: start, end: _position));
      return null;
    }
    if (next == "u") {
      final digits = source.substring(start + 2, min(start + 6, source.length));
      if (_hexadecimal.hasMatch(digits)) {
        chars.writeCharCode(int.parse(digits, radix: 16));
        _position += 6;
        escapes.add((start: start, end: _position));
        return null;
      }
    }
    chars.write(r"\");
    _position++;
    return r"Unknown escape; write \\ for a backslash";
  }

  /// Reads the hole at `$`. The second value is a problem that ends the string.
  (FormulaHole, String?) _hole() {
    final start = _position++;
    if (_at(_position) != "{") {
      final name = _word();
      return (FormulaHole([name, _endToken()], null, start, _position), null);
    }
    _position++;
    if (_holeDepth >= _maximumHoles) {
      _position = source.length;
      return (
        FormulaHole([_endToken()], null, start, _position),
        "Text holes nest too deeply",
      );
    }
    _holeDepth++;
    final hole = _holeBody(start);
    _holeDepth--;
    return hole;
  }

  FormulaToken _endToken() =>
      FormulaToken(FormulaTokenKind.end, _position, _position);

  (FormulaHole, String?) _holeBody(int start) {
    final tokens = <FormulaToken>[];
    // Brackets and open ternaries, to tell the hole's `}` and its format's `:`
    // from inner ones.
    var depth = 0;
    var ternaries = 0;
    while (true) {
      _skipSpaceAndComments();
      final char = _at(_position);
      if (char == null || char == "\n") {
        tokens.add(_endToken());
        return (FormulaHole(tokens, null, start, _position), _unclosedHole);
      }
      if (char == "}" && depth == 0) {
        tokens.add(_endToken());
        _position++;
        return (FormulaHole(tokens, null, start, _position), null);
      }
      if (char == ":" && depth == 0 && ternaries == 0) {
        return _formatHole(start, tokens);
      }
      final token = _next();
      tokens.add(token);
      if (FormulaTokenKind.openers.contains(token.kind)) {
        depth++;
      } else if (FormulaTokenKind.closers.contains(token.kind)) {
        depth = max(0, depth - 1);
      } else if (depth == 0 && token.kind == FormulaTokenKind.question) {
        ternaries++;
      } else if (depth == 0 && token.kind == FormulaTokenKind.colon) {
        ternaries--;
      }
    }
  }

  /// The text after a top level `:` in a hole, as written up to its `}`.
  (FormulaHole, String?) _formatHole(int start, List<FormulaToken> tokens) {
    tokens.add(_endToken());
    final from = ++_position;
    while (!_atEnd && !const {"}", "\n", '"'}.contains(source[_position])) {
      _position++;
    }
    final format = source.substring(from, _position);
    final closed = _startsWith("}");
    if (closed) _position++;
    return (
      FormulaHole(tokens, format, start, _position),
      closed ? null : _unclosedHole,
    );
  }
}
