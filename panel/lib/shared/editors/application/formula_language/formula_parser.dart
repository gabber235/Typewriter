import "package:typewriter_panel/typewriter_panel.dart";

part "formula_parser_expressions.dart";
part "formula_parser_lines.dart";
part "formula_parser_types.dart";

/// Shared by a parser and the parsers of its text holes.
final class _Nesting {
  int depth = 0;
}

/// Reads tokens into a tree, as `Parser.kt` of the Realm and the grammar beside
/// it do. The shared cases in `formula_syntax_conformance.json` keep the two
/// equal, so a rule that changes there changes here.
///
/// Every loop takes a token or stops, and every recursion goes through
/// [_nested], so no text loops forever or overflows the stack.
final class FormulaParser {
  FormulaParser(List<FormulaToken> tokens, {bool changes = false})
    : this._(tokens, [], _Nesting(), changes: changes);

  FormulaParser._(
    this._tokens,
    this._problems,
    this._nesting, {
    required this.changes,
  });

  static const _maximumDepth = 160;

  final List<FormulaToken> _tokens;
  final List<FormulaSyntaxProblem> _problems;
  final _Nesting _nesting;

  /// Whether lines may change stored values.
  final bool changes;

  var _index = 0;
  var _newlinesIgnored = false;

  /// Whether `{` after a value starts a trailing lambda. Not in `if let`, where
  /// it starts the branch.
  var _trailingLambdas = true;

  /// How many enclosing constructs wait for each closing bracket.
  final _closersAwaited = <FormulaTokenKind, int>{};

  /// What the innermost construct takes next, such as `,` in a call.
  var _separators = const <FormulaTokenKind>{};

  /// The end of the last token taken.
  var _previousEnd = 0;

  /// The problems, in the order of the text, once the whole text was read.
  List<FormulaSyntaxProblem> finish(List<FormulaSyntaxProblem> ofLexer) {
    _skipLineEnds();
    if (!_at(FormulaTokenKind.end)) {
      final start = _peek.start;
      while (!_at(FormulaTokenKind.end)) {
        _advance();
      }
      _report(start, _spanEnd(start), "Expected the end of the text");
    }
    final all = [..._problems, ...ofLexer];
    // Problems at one place keep the order they were found in.
    mergeSort(all, compare: (a, b) => a.start.compareTo(b.start));
    return all;
  }

  int _significant(int from) {
    var at = from;
    if (_newlinesIgnored) {
      while (_tokens[at].kind == FormulaTokenKind.newline) {
        at++;
      }
    }
    return at;
  }

  /// The next token. Brackets skip newlines, which end nothing in them.
  FormulaToken get _peek => _tokens[_significant(_index)];

  /// The next token, a newline included even inside brackets.
  FormulaToken get _peekRaw => _tokens[_index];

  FormulaToken _peekAt(int ahead) {
    var at = _significant(_index);
    for (var step = 0; step < ahead; step++) {
      at = _significant(min(at + 1, _tokens.length - 1));
    }
    return _tokens[at];
  }

  bool _at(FormulaTokenKind kind) => _peek.kind == kind;

  FormulaToken _advance() {
    final at = _significant(_index);
    final token = _tokens[at];
    if (token.kind != FormulaTokenKind.end) _index = at + 1;
    _previousEnd = token.end;
    if (token.problem case final problem?) {
      _report(token.start, token.end, problem);
    }
    return token;
  }

  FormulaToken? _accept(FormulaTokenKind kind) => _at(kind) ? _advance() : null;

  /// Takes [kind], or says that [what] is missing where the next token starts.
  FormulaToken? _expect(FormulaTokenKind kind, String what) {
    final token = _accept(kind);
    if (token == null) _reportMissing("Expected $what");
    return token;
  }

  void _report(int start, int end, String message) {
    // More problems at one place say nothing the first one did not.
    if (_problems.lastOrNull?.start == start) return;
    _problems.add(FormulaSyntaxProblem(start, end, message));
  }

  void _reportMissing(String message) =>
      _report(_peek.start, _peek.start, message);

  /// Where a part from [start] ends, which also covers [last]: that can be an
  /// empty error after the text that was taken.
  int _spanEnd(int start, [FormulaNode? last]) =>
      max(max(start, _previousEnd), last?.end ?? 0);

  FormulaNode _node(
    FormulaNodeKind kind,
    int start, {
    String text = "",
    List<FormulaNode> children = const [],
    FormulaNode? last,
  }) => FormulaNode(
    kind,
    start,
    _spanEnd(start, last),
    text: text,
    children: children,
  );

  /// Whether the next token ends what is being read.
  bool get _atStop {
    final kind = _peek.kind;
    return kind == FormulaTokenKind.end ||
        kind == FormulaTokenKind.newline ||
        kind == FormulaTokenKind.semicolon ||
        (_closersAwaited[kind] ?? 0) > 0 ||
        _separators.contains(kind);
  }

  static bool _endsLine(FormulaTokenKind kind) =>
      kind == FormulaTokenKind.newline || kind == FormulaTokenKind.semicolon;

  bool get _atLineEnd =>
      _endsLine(_peekRaw.kind) || _peekRaw.kind == FormulaTokenKind.end;

  void _skipLineEnds() {
    while (_endsLine(_peekRaw.kind)) {
      _index++;
    }
  }

  void _skipNewlines() {
    while (_peekRaw.kind == FormulaTokenKind.newline) {
      _index++;
    }
  }

  /// Skips newlines when one of [kinds] stands after them, so the line goes on
  /// there.
  void _continueLineBefore(Set<FormulaTokenKind> kinds) {
    if (_newlinesIgnored || _peekRaw.kind != FormulaTokenKind.newline) return;
    var at = _index;
    while (_tokens[at].kind == FormulaTokenKind.newline) {
      at++;
    }
    if (kinds.contains(_tokens[at].kind)) _index = at;
  }

  /// Reads [body] inside a bracket, then takes its [closer] when it [closes].
  T _inside<T>(
    FormulaTokenKind closer,
    T Function() body, {
    required bool ignoreNewlines,
    Set<FormulaTokenKind> accepted = const {},
    bool closes = true,
  }) {
    final outerNewlines = _newlinesIgnored;
    final outerSeparators = _separators;
    final outerTrailing = _trailingLambdas;
    _newlinesIgnored = ignoreNewlines;
    _separators = accepted;
    _trailingLambdas = true;
    _closersAwaited[closer] = (_closersAwaited[closer] ?? 0) + 1;
    final result = body();
    if (closes) _expect(closer, "`${closer.symbol}`");
    _closersAwaited[closer] = _closersAwaited[closer]! - 1;
    _newlinesIgnored = outerNewlines;
    _separators = outerSeparators;
    _trailingLambdas = outerTrailing;
    return result;
  }

  /// Reads [body] with [extra] as separators too, such as `else` after the
  /// branch of an `if`.
  T _accepting<T>(Set<FormulaTokenKind> extra, T Function() body) {
    final outer = _separators;
    _separators = {...outer, ...extra};
    final result = body();
    _separators = outer;
    return result;
  }

  T _withoutTrailingLambdas<T>(T Function() body) {
    final outer = _trailingLambdas;
    _trailingLambdas = false;
    final result = body();
    _trailingLambdas = outer;
    return result;
  }

  /// Whether the next tokens, newlines skipped, are all of [allowed] up to
  /// [target]. It tells the parameters of a lambda from its body.
  bool _scanReaches(Set<FormulaTokenKind> allowed, FormulaTokenKind target) {
    var at = _index;
    while (_tokens[at].kind == FormulaTokenKind.newline) {
      at++;
    }
    while (allowed.contains(_tokens[at].kind)) {
      at++;
    }
    return _tokens[at].kind == target;
  }

  /// Reads [body] some [levels] deeper. Past the limit the rest of the nested
  /// part is skipped, and [tooDeep] stands for it.
  FormulaNode _nested(
    FormulaNode Function() body, {
    int levels = 1,
    FormulaNode Function(int start, int end) tooDeep = _tooDeep,
  }) {
    if (!_fits(levels)) {
      final start = _peek.start;
      _skipToStop();
      final end = _spanEnd(start);
      _report(start, end, "This part nests too deeply");
      return tooDeep(start, end);
    }
    _nesting.depth += levels;
    final result = body();
    _nesting.depth -= levels;
    return result;
  }

  static FormulaNode _tooDeep(int start, int end) => FormulaNode(
    FormulaNodeKind.error,
    start,
    end,
    text: "This part nests too deeply",
  );

  bool _fits(int levels) => _nesting.depth + levels <= _maximumDepth;

  /// Skips tokens, brackets as a whole, until one that ends what encloses them.
  void _skipToStop() {
    var open = 0;
    while (true) {
      final kind = _peek.kind;
      if (kind == FormulaTokenKind.end || (open == 0 && _atStop)) return;
      if (FormulaTokenKind.openers.contains(kind)) open++;
      if (FormulaTokenKind.closers.contains(kind) && open > 0) open--;
      _advance();
    }
  }

  FormulaNode _missingValue() {
    final at = _peek.start;
    _reportMissing("Expected a value");
    return FormulaNode(FormulaNodeKind.error, at, at, text: "Expected a value");
  }

  /// Takes a token that cannot start [what], as an error.
  FormulaNode _unexpected(
    String what, {
    FormulaNodeKind kind = FormulaNodeKind.error,
  }) {
    final token = _advance();
    final found = token.text.isEmpty ? _kindName(token.kind) : token.text;
    final message = "Expected $what, found `$found`";
    if (token.problem == null) _report(token.start, token.end, message);
    return FormulaNode(kind, token.start, token.end, text: message);
  }

  /// What the Realm calls a token without text.
  static String _kindName(FormulaTokenKind kind) =>
      kind.name[0].toUpperCase() + kind.name.substring(1);

  FormulaNode _nameOf(FormulaToken token) => FormulaNode(
    FormulaNodeKind.name,
    token.start,
    token.end,
    text: token.text,
  );

  /// The name at the next token, or an empty one there with a problem, so a
  /// half typed `a.` keeps its shape.
  FormulaNode _expectName(String what) {
    if (_at(FormulaTokenKind.identifier)) return _nameOf(_advance());
    _reportMissing("Expected $what");
    return FormulaNode(FormulaNodeKind.name, _peek.start, _peek.start);
  }
}
