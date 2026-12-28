part of "formula_parser.dart";

const _changeOperators = {
  FormulaTokenKind.assign,
  FormulaTokenKind.plusAssign,
  FormulaTokenKind.minusAssign,
  FormulaTokenKind.timesAssign,
  FormulaTokenKind.divideAssign,
  FormulaTokenKind.questionAssign,
};

const _changeLine =
    "A change line such as `x += 1` belongs in a change field; a formula only "
    "computes a value";

const _patternSeparators = {
  FormulaTokenKind.comma,
  FormulaTokenKind.arrow,
  FormulaTokenKind.ifWord,
};

/// Lines, blocks and what holds them: `let`, local functions, `if` and `when`.
extension FormulaLines on FormulaParser {
  /// A whole formula: one value, or lines whose value is that of the last one.
  FormulaNode formula() {
    final lines = _lines(null);
    if (lines.isEmpty) return _missingValue();
    if (lines case [final only] when !_isBinding(only)) return only;
    return _node(
      FormulaNodeKind.block,
      lines.first.start,
      children: lines,
      last: lines.last,
    );
  }

  static bool _isBinding(FormulaNode line) =>
      line.kind == FormulaNodeKind.let || line.kind == FormulaNodeKind.function;

  List<FormulaNode> _lines(FormulaTokenKind? closer) {
    final lines = <FormulaNode>[];
    bool closing() => closer != null && _at(closer);
    while (true) {
      _skipLineEnds();
      if (_at(FormulaTokenKind.end) || closing()) return lines;
      final before = _index;
      lines.add(_at(FormulaTokenKind.let) ? _let() : _statement());
      if (!_atLineEnd && !closing()) lines.add(_restOfLine());
      if (_index == before && !_at(FormulaTokenKind.end)) {
        lines.add(_unexpected("a line"));
      }
    }
  }

  FormulaNode _statement() {
    final target = _expression();
    if (!changes || !_changeOperators.contains(_peek.kind)) return target;
    final operator = _advance().kind;
    final right = _expression();
    final end = _spanEnd(target.start, right);
    final combined = switch (operator) {
      FormulaTokenKind.plusAssign => "+",
      FormulaTokenKind.minusAssign => "-",
      FormulaTokenKind.timesAssign => "*",
      FormulaTokenKind.divideAssign => "/",
      _ => null,
    };
    return FormulaNode(
      FormulaNodeKind.assignment,
      target.start,
      end,
      text: operator == FormulaTokenKind.questionAssign ? "?=" : "=",
      children: [
        target,
        if (combined == null)
          right
        else
          FormulaNode(
            FormulaNodeKind.binary,
            target.start,
            end,
            text: combined,
            children: [target, right],
          ),
      ],
    );
  }

  FormulaNode _restOfLine() {
    final start = _peek.start;
    final message = _changeOperators.contains(_peek.kind)
        ? _changeLine
        : "Expected the end of the line";
    _skipToStop();
    final end = _spanEnd(start);
    _report(start, end, message);
    return FormulaNode(FormulaNodeKind.error, start, end, text: message);
  }

  FormulaNode _let() {
    final start = _advance().start;
    if (_at(FormulaTokenKind.identifier) &&
        _peekAt(1).kind == FormulaTokenKind.leftParen) {
      return _localFunction(start);
    }
    final binding = _binding();
    _expect(FormulaTokenKind.assign, "`=` and the value");
    final value = _accepting({FormulaTokenKind.elseWord}, _expression);
    final otherwise = _accept(FormulaTokenKind.elseWord) == null
        ? null
        : _branch();
    return _node(
      FormulaNodeKind.let,
      start,
      children: [binding, value, ?otherwise],
      last: otherwise ?? value,
    );
  }

  FormulaNode _localFunction(int start) {
    final name = _nameOf(_advance());
    final parameters = _parameterList();
    final result = _accept(FormulaTokenKind.colon) == null ? null : _type();
    _expect(FormulaTokenKind.assign, "`=` and the function's body");
    final body = _expression();
    return _node(
      FormulaNodeKind.function,
      start,
      text: result == null ? "" : ":",
      children: [name, ...parameters, ?result, body],
      last: body,
    );
  }

  /// A name with an optional type, or `(a, b)` for the parts of a value.
  FormulaNode _binding() {
    final start = _peek.start;
    if (_at(FormulaTokenKind.leftParen)) {
      final parts = _bindingList();
      return _node(
        FormulaNodeKind.destructuring,
        start,
        children: parts,
        last: parts.lastOrNull,
      );
    }
    final name = _expectName("a name");
    final type = _accept(FormulaTokenKind.colon) == null ? null : _type();
    return _node(
      FormulaNodeKind.binding,
      start,
      children: [name, ?type],
      last: type ?? name,
    );
  }

  List<FormulaNode> _bindingList() {
    _advance();
    return _inside(
      FormulaTokenKind.rightParen,
      () => _separated(FormulaTokenKind.rightParen, _binding),
      ignoreNewlines: true,
      accepted: {FormulaTokenKind.comma},
    );
  }

  /// What [item] reads between commas, up to [closer].
  List<FormulaNode> _separated(
    FormulaTokenKind closer,
    FormulaNode Function() item,
  ) {
    final items = <FormulaNode>[];
    while (!_at(closer) && !_at(FormulaTokenKind.end)) {
      items.add(item());
      if (_accept(FormulaTokenKind.comma) == null) break;
    }
    return items;
  }

  /// `if (c) a else b`, and `if let x = value { a } else { b }`.
  FormulaNode _if() {
    final start = _advance().start;
    final condition = _at(FormulaTokenKind.let)
        ? _letCondition(trailingLambdas: false)
        : _parenthesizedCondition();
    final then = _accepting({FormulaTokenKind.elseWord}, _branch);
    _continueLineBefore({FormulaTokenKind.elseWord});
    final otherwise = _accept(FormulaTokenKind.elseWord) == null
        ? null
        : _branch();
    return _node(
      FormulaNodeKind.ifElse,
      start,
      children: [condition, then, ?otherwise],
      last: otherwise ?? then,
    );
  }

  FormulaNode _parenthesizedCondition() {
    if (_accept(FormulaTokenKind.leftParen) == null) {
      _reportMissing("Expected `(` and the condition");
      return _withoutTrailingLambdas(_expression);
    }
    return _inside(
      FormulaTokenKind.rightParen,
      _expression,
      ignoreNewlines: true,
    );
  }

  FormulaNode _letCondition({required bool trailingLambdas}) {
    final start = _advance().start;
    final binding = _binding();
    _expect(FormulaTokenKind.assign, "`=` and the value");
    final value = trailingLambdas
        ? _expression()
        : _withoutTrailingLambdas(_expression);
    return _node(
      FormulaNodeKind.letCondition,
      start,
      children: [binding, value],
      last: value,
    );
  }

  /// A block in braces, or one value.
  FormulaNode _branch() {
    if (!_at(FormulaTokenKind.leftBrace)) return _statement();
    final start = _advance().start;
    final lines = _inside(
      FormulaTokenKind.rightBrace,
      () => _lines(FormulaTokenKind.rightBrace),
      ignoreNewlines: false,
    );
    return _node(
      FormulaNodeKind.block,
      start,
      children: lines,
      last: lines.lastOrNull,
    );
  }

  FormulaNode _when() {
    final start = _advance().start;
    final subject = _at(FormulaTokenKind.leftParen) ? _subject() : null;
    final text = subject == null ? "" : "subject";
    if (_expect(FormulaTokenKind.leftBrace, "`{` and the arms of the when") ==
        null) {
      return _node(
        FormulaNodeKind.when,
        start,
        text: text,
        children: [?subject],
        last: subject,
      );
    }
    final arms = _inside(
      FormulaTokenKind.rightBrace,
      _arms,
      ignoreNewlines: false,
    );
    return _node(
      FormulaNodeKind.when,
      start,
      text: text,
      children: [?subject, ...arms],
      last: arms.lastOrNull ?? subject,
    );
  }

  FormulaNode _subject() {
    _advance();
    return _inside(
      FormulaTokenKind.rightParen,
      () => _at(FormulaTokenKind.let)
          ? _letCondition(trailingLambdas: true)
          : _expression(),
      ignoreNewlines: true,
    );
  }

  List<FormulaNode> _arms() {
    final arms = <FormulaNode>[];
    while (true) {
      _skipLineEnds();
      if (_at(FormulaTokenKind.rightBrace) || _at(FormulaTokenKind.end)) {
        return arms;
      }
      final before = _index;
      arms.add(_arm());
      if (!_atLineEnd && !_at(FormulaTokenKind.rightBrace)) _restOfLine();
      if (_index == before && !_at(FormulaTokenKind.end)) _unexpected("an arm");
    }
  }

  FormulaNode _arm() {
    final start = _peek.start;
    final patterns = <FormulaNode>[];
    _accepting(_patternSeparators, () {
      do {
        patterns.add(_pattern());
      } while (_accept(FormulaTokenKind.comma) != null);
    });
    final guard = _accept(FormulaTokenKind.ifWord) == null
        ? null
        : _accepting({FormulaTokenKind.arrow}, _expression);
    _expect(FormulaTokenKind.arrow, "`->` and the arm's value");
    final body = _branch();
    return _node(
      FormulaNodeKind.arm,
      start,
      text: guard == null ? "" : "if",
      children: [...patterns, ?guard, body],
      last: body,
    );
  }

  FormulaNode _pattern() {
    final start = _peek.start;
    switch (_peek.kind) {
      case FormulaTokenKind.elseWord:
        final token = _advance();
        return FormulaNode(FormulaNodeKind.elsePattern, token.start, token.end);
      case FormulaTokenKind.isWord:
        _advance();
        final type = _type();
        final bindings = _peekRaw.kind == FormulaTokenKind.leftParen
            ? _bindingList()
            : const <FormulaNode>[];
        return _node(
          FormulaNodeKind.isPattern,
          start,
          children: [type, ...bindings],
          last: bindings.lastOrNull ?? type,
        );
      case FormulaTokenKind.inWord:
        _advance();
        final value = _expression();
        return _node(
          FormulaNodeKind.inPattern,
          start,
          children: [value],
          last: value,
        );
      default:
        final value = _expression();
        return _node(
          FormulaNodeKind.valuePattern,
          start,
          children: [value],
          last: value,
        );
    }
  }
}
