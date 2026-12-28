part of "formula_parser.dart";

/// How tight each operator binds, loosest first, as in the Realm.
int? _precedenceOf(FormulaTokenKind kind) => switch (kind) {
  FormulaTokenKind.question => 1,
  FormulaTokenKind.orOr || FormulaTokenKind.or => 2,
  FormulaTokenKind.andAnd || FormulaTokenKind.and => 3,
  FormulaTokenKind.equalEqual || FormulaTokenKind.notEqual => 4,
  FormulaTokenKind.less ||
  FormulaTokenKind.lessOrEqual ||
  FormulaTokenKind.greater ||
  FormulaTokenKind.greaterOrEqual => 5,
  FormulaTokenKind.inWord ||
  FormulaTokenKind.notIn ||
  FormulaTokenKind.isWord ||
  FormulaTokenKind.notIs => 6,
  FormulaTokenKind.elvis => 7,
  FormulaTokenKind.range => 8,
  FormulaTokenKind.plus || FormulaTokenKind.minus => 9,
  FormulaTokenKind.star ||
  FormulaTokenKind.slash ||
  FormulaTokenKind.percent => 10,
  FormulaTokenKind.safeAs => 11,
  _ => null,
};

const _comparisonPrecedence = 5;
const _ternaryPrecedence = 1;

/// Operators that go on with the line before them, as in Kotlin.
const _lineContinuations = {
  FormulaTokenKind.elvis,
  FormulaTokenKind.andAnd,
  FormulaTokenKind.orOr,
  FormulaTokenKind.and,
  FormulaTokenKind.or,
};
const _memberContinuations = {FormulaTokenKind.dot, FormulaTokenKind.safeDot};

/// What can stand between `{` and `->` in the parameters of a lambda.
const _parameterTokens = {
  FormulaTokenKind.identifier,
  FormulaTokenKind.comma,
  FormulaTokenKind.colon,
  FormulaTokenKind.leftParen,
  FormulaTokenKind.rightParen,
  FormulaTokenKind.less,
  FormulaTokenKind.greater,
  FormulaTokenKind.question,
  FormulaTokenKind.dot,
  FormulaTokenKind.newline,
};

/// Values: a Pratt parser for the operators, and descent for all else.
extension on FormulaParser {
  FormulaNode _expression() => _binary(0);

  /// Operators that bind at least as tight as [minimum], left to right.
  FormulaNode _binary(int minimum) => _nested(() {
    final start = _peek.start;
    var left = _prefix();
    var steps = 0;
    while (true) {
      _continueLineBefore(_lineContinuations);
      final precedence = _precedenceOf(_peek.kind);
      if (precedence == null || precedence < minimum) return left;
      steps++;
      final operand = left;
      left = _nested(
        () => _infix(operand, start, precedence),
        levels: steps,
        tooDeep: (_, end) => FormulaParser._tooDeep(start, end),
      );
    }
  });

  FormulaNode _infix(FormulaNode left, int start, int precedence) {
    if (precedence == _comparisonPrecedence) return _comparison(left, start);
    final operator = _advance();
    switch (operator.kind) {
      case FormulaTokenKind.question:
        return _ternary(left, start);
      case FormulaTokenKind.isWord ||
          FormulaTokenKind.notIs ||
          FormulaTokenKind.safeAs:
        final type = _type();
        return _node(
          operator.kind == FormulaTokenKind.safeAs
              ? FormulaNodeKind.cast
              : FormulaNodeKind.typeTest,
          start,
          text: operator.text,
          children: [left, type],
          last: type,
        );
      default:
        _skipNewlines();
        final rightAssociative = operator.kind == FormulaTokenKind.elvis;
        final right = _binary(rightAssociative ? precedence : precedence + 1);
        return _node(
          FormulaNodeKind.binary,
          start,
          text: switch (operator.kind) {
            FormulaTokenKind.andAnd => "and",
            FormulaTokenKind.orOr => "or",
            _ => operator.text,
          },
          children: [left, right],
          last: right,
        );
    }
  }

  /// `0 < x < 10` is one chain, and not `(0 < x) < 10`.
  FormulaNode _comparison(FormulaNode left, int start) {
    final operators = <String>[];
    final operands = [left];
    while (_precedenceOf(_peek.kind) == _comparisonPrecedence) {
      operators.add(_advance().text);
      _skipNewlines();
      operands.add(_binary(_comparisonPrecedence + 1));
    }
    return _node(
      operators.length == 1
          ? FormulaNodeKind.binary
          : FormulaNodeKind.comparison,
      start,
      text: operators.join(" "),
      children: operands,
      last: operands.last,
    );
  }

  FormulaNode _ternary(FormulaNode condition, int start) {
    _skipNewlines();
    final then = _accepting({
      FormulaTokenKind.colon,
    }, () => _binary(_ternaryPrecedence));
    _expect(
      FormulaTokenKind.colon,
      "`:` and the value when the condition is false",
    );
    _skipNewlines();
    final otherwise = _binary(_ternaryPrecedence);
    return _node(
      FormulaNodeKind.ifElse,
      start,
      children: [condition, then, otherwise],
      last: otherwise,
    );
  }

  FormulaNode _prefix() => _nested(() {
    final start = _peek.start;
    final operator = switch (_peek.kind) {
      FormulaTokenKind.minus => "-",
      FormulaTokenKind.bang || FormulaTokenKind.not => "not",
      _ => null,
    };
    if (operator == null) return _postfix(start, _primary());
    _advance();
    final value = _prefix();
    return _node(
      FormulaNodeKind.unary,
      start,
      text: operator,
      children: [value],
      last: value,
    );
  });

  /// Members, calls, indexing and trailing lambdas after a value. A bracket has
  /// to start on the line of the value.
  FormulaNode _postfix(int start, FormulaNode first) {
    var value = first;
    var steps = 0;
    while (true) {
      _continueLineBefore(_memberContinuations);
      final target = value;
      final step = switch (_peekRaw.kind) {
        _ when _memberContinuations.contains(_peek.kind) => () => _member(
          target,
          start,
        ),
        FormulaTokenKind.leftParen => () => _call(target, start),
        FormulaTokenKind.leftBracket => () => _indexing(target, start),
        FormulaTokenKind.leftBrace when _trailingLambdas =>
          () => _trailingLambda(target, start),
        _ => null,
      };
      if (step == null) return value;
      steps++;
      value = _nested(
        step,
        levels: steps,
        tooDeep: (_, end) => FormulaParser._tooDeep(start, end),
      );
    }
  }

  FormulaNode _member(FormulaNode target, int start) {
    final dot = _advance();
    _skipNewlines();
    final name = _expectName("a member name");
    return _node(
      FormulaNodeKind.member,
      start,
      text: dot.text,
      children: [target, name],
      last: name,
    );
  }

  FormulaNode _call(FormulaNode callee, int start) {
    _advance();
    final arguments = _inside(
      FormulaTokenKind.rightParen,
      () => _separated(FormulaTokenKind.rightParen, _argument),
      ignoreNewlines: true,
      accepted: {FormulaTokenKind.comma},
    );
    final trailing =
        _peekRaw.kind == FormulaTokenKind.leftBrace && _trailingLambdas
        ? _lambda()
        : null;
    return _node(
      FormulaNodeKind.call,
      start,
      text: trailing == null ? "" : "{}",
      children: [callee, ...arguments, ?trailing],
      last: trailing ?? arguments.lastOrNull,
    );
  }

  FormulaNode _argument() {
    final start = _peek.start;
    FormulaNode? name;
    if (_at(FormulaTokenKind.identifier) &&
        _peekAt(1).kind == FormulaTokenKind.assign) {
      name = _nameOf(_advance());
      _advance();
    }
    final value = _expression();
    return _node(
      FormulaNodeKind.argument,
      start,
      text: name == null ? "" : "=",
      children: [?name, value],
      last: value,
    );
  }

  FormulaNode _indexing(FormulaNode target, int start) {
    _advance();
    final index = _inside(
      FormulaTokenKind.rightBracket,
      _expression,
      ignoreNewlines: true,
    );
    return _node(
      FormulaNodeKind.indexing,
      start,
      children: [target, index],
      last: index,
    );
  }

  FormulaNode _trailingLambda(FormulaNode callee, int start) {
    final lambda = _lambda();
    final joins = callee.kind == FormulaNodeKind.call && callee.text.isEmpty;
    return _node(
      FormulaNodeKind.call,
      start,
      text: "{}",
      children: [
        ...joins ? callee.children : [callee],
        lambda,
      ],
      last: lambda,
    );
  }

  FormulaNode _primary() {
    final token = _peek;
    switch (token.kind) {
      case FormulaTokenKind.identifier:
        return _nameOf(_advance());
      case FormulaTokenKind.integer:
        _advance();
        // Only its size can be wrong with a whole number.
        return token.problem == null
            ? _literal(token, "integer")
            : _wrongNumber(token);
      case FormulaTokenKind.decimal:
        _advance();
        return token.problem == null
            ? _literal(token, "decimal")
            : _wrongNumber(token);
      case FormulaTokenKind.trueWord || FormulaTokenKind.falseWord:
        _advance();
        return _literal(token, "bool");
      case FormulaTokenKind.nullWord:
        _advance();
        return _literal(token, "null");
      case FormulaTokenKind.text:
        return _string();
      case FormulaTokenKind.leftParen:
        _advance();
        return _inside(
          FormulaTokenKind.rightParen,
          _expression,
          ignoreNewlines: true,
        );
      case FormulaTokenKind.leftBracket:
        return _collection();
      case FormulaTokenKind.leftBrace:
        return _lambda();
      case FormulaTokenKind.ifWord:
        return _if();
      case FormulaTokenKind.when:
        return _when();
      case FormulaTokenKind.dot:
        return _shorthand();
      default:
        return _atStop ? _missingValue() : _unexpected("a value");
    }
  }

  FormulaNode _literal(FormulaToken token, String text) =>
      FormulaNode(FormulaNodeKind.literal, token.start, token.end, text: text);

  FormulaNode _wrongNumber(FormulaToken token) => FormulaNode(
    FormulaNodeKind.error,
    token.start,
    token.end,
    text: token.problem!,
  );

  /// `[a, b]` is a list, `[a: 1]` a map, and `[:]` the empty map.
  FormulaNode _collection() {
    final start = _advance().start;
    final (kind, items) = _inside(
      FormulaTokenKind.rightBracket,
      () {
        if (_accept(FormulaTokenKind.colon) != null) {
          return (FormulaNodeKind.map, const <FormulaNode>[]);
        }
        if (_at(FormulaTokenKind.rightBracket)) {
          return (FormulaNodeKind.list, const <FormulaNode>[]);
        }
        return _items();
      },
      ignoreNewlines: true,
      accepted: {FormulaTokenKind.comma, FormulaTokenKind.colon},
    );
    return _node(kind, start, children: items, last: items.lastOrNull);
  }

  (FormulaNodeKind, List<FormulaNode>) _items() {
    bool another() =>
        _accept(FormulaTokenKind.comma) != null &&
        !_at(FormulaTokenKind.rightBracket);
    final items = [_expression()];
    if (_accept(FormulaTokenKind.colon) == null) {
      while (another()) {
        items.add(_expression());
      }
      return (FormulaNodeKind.list, items);
    }
    items.add(_expression());
    while (another()) {
      items.add(_expression());
      _expect(FormulaTokenKind.colon, "`:` and the entry's value");
      items.add(_expression());
    }
    return (FormulaNodeKind.map, items);
  }

  /// `.is_veteran` or `.stats.coins`.
  FormulaNode _shorthand() {
    final start = _advance().start;
    final path = [_expectName("a member name")];
    while (_at(FormulaTokenKind.dot) && _fits(path.length + 1)) {
      _advance();
      path.add(_expectName("a member name"));
    }
    return _node(
      FormulaNodeKind.shorthand,
      start,
      children: path,
      last: path.last,
    );
  }

  FormulaNode _string() {
    final token = _advance();
    if (!token.pieces.any((piece) => piece is FormulaHole)) {
      return _literal(token, "text");
    }
    return FormulaNode(
      FormulaNodeKind.template,
      token.start,
      token.end,
      children: [
        for (final piece in token.pieces)
          switch (piece) {
            FormulaChars(:final start, :final end) => FormulaNode(
              FormulaNodeKind.chars,
              start,
              end,
            ),
            FormulaHole(
              :final tokens,
              :final format,
              :final start,
              :final end,
            ) =>
              FormulaNode(
                FormulaNodeKind.hole,
                start,
                end,
                text: format ?? "",
                children: [
                  FormulaParser._(
                    tokens,
                    _problems,
                    _nesting,
                    changes: false,
                  )._hole(),
                ],
              ),
          },
      ],
    );
  }

  FormulaNode _hole() => _inside(
    FormulaTokenKind.rightBrace,
    () {
      final value = _at(FormulaTokenKind.end) ? _missingValue() : _expression();
      if (!_at(FormulaTokenKind.end)) {
        final start = _peek.start;
        while (!_at(FormulaTokenKind.end)) {
          _advance();
        }
        _report(start, _spanEnd(start), "Expected `}` to close the hole");
      }
      return value;
    },
    ignoreNewlines: true,
    closes: false,
  );

  FormulaNode _lambda() {
    final start = _advance().start;
    final (parameters, body) = _inside(FormulaTokenKind.rightBrace, () {
      final parameters = _scanReaches(_parameterTokens, FormulaTokenKind.arrow)
          ? _lambdaParameters()
          : const <FormulaNode>[];
      final bodyStart = _peek.start;
      final lines = _lines(FormulaTokenKind.rightBrace);
      return (
        parameters,
        _node(
          FormulaNodeKind.block,
          bodyStart,
          children: lines,
          last: lines.lastOrNull,
        ),
      );
    }, ignoreNewlines: false);
    return _node(
      FormulaNodeKind.lambda,
      start,
      children: [...parameters, body],
      last: body,
    );
  }

  List<FormulaNode> _lambdaParameters() {
    _skipNewlines();
    final parameters = <FormulaNode>[];
    _accepting({FormulaTokenKind.comma, FormulaTokenKind.arrow}, () {
      if (_at(FormulaTokenKind.arrow)) return;
      do {
        parameters.add(_binding());
      } while (_accept(FormulaTokenKind.comma) != null);
    });
    _expect(FormulaTokenKind.arrow, "`->` after the lambda's parameters");
    return parameters;
  }
}
