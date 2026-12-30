part of "formula_parser.dart";

const _functionNeedsNames =
    "A function type names its parameters, as in `(level: Int) -> Int`";

/// Types: named and generic ones, nullable ones, functions with their context,
/// records and unions.
extension FormulaTypes on FormulaParser {
  /// A whole written type, such as that of a definition.
  FormulaNode wholeType() {
    _skipLineEnds();
    return _type();
  }

  /// `?` makes a type nullable only when it touches it, so `x is Open ? a : b`
  /// stays a ternary.
  FormulaNode _type() => _nested(
    () {
      final start = _peek.start;
      final type = _typePrimary();
      bool touches() =>
          _peekRaw.kind == FormulaTokenKind.question &&
          _peekRaw.start == _previousEnd;
      if (!touches()) return type;
      while (touches()) {
        _advance();
      }
      return _node(
        FormulaNodeKind.nullableType,
        start,
        children: [type],
        last: type,
      );
    },
    tooDeep: (start, end) => FormulaNode(
      FormulaNodeKind.errorType,
      start,
      end,
      text: "This type nests too deeply",
    ),
  );

  FormulaNode _typePrimary() {
    final token = _peek;
    if (token.kind == FormulaTokenKind.leftParen) {
      return _functionType(token.start, const []);
    }
    if (token.kind == FormulaTokenKind.identifier) {
      // These words start a form only before the bracket it needs.
      return switch ((token.text, _peekAt(1).kind)) {
        ("context", FormulaTokenKind.leftParen) => _contextFunctionType(),
        ("record", FormulaTokenKind.leftBrace) => _membersType(
          FormulaNodeKind.recordType,
          _parameter,
        ),
        ("union", FormulaTokenKind.leftBrace) => _membersType(
          FormulaNodeKind.unionType,
          () =>
              _at(FormulaTokenKind.identifier) &&
                  _peekAt(1).kind == FormulaTokenKind.colon
              ? _parameter()
              : _unionCase(),
        ),
        _ => _namedType(),
      };
    }
    if (!_atStop) {
      return _unexpected("a type", kind: FormulaNodeKind.errorType);
    }
    _reportMissing("Expected a type");
    return FormulaNode(
      FormulaNodeKind.errorType,
      token.start,
      token.start,
      text: "Expected a type",
    );
  }

  FormulaNode _namedType() {
    final start = _peek.start;
    final path = [_nameOf(_advance())];
    while (_at(FormulaTokenKind.dot) &&
        _peekAt(1).kind == FormulaTokenKind.identifier &&
        _fits(path.length)) {
      _advance();
      path.add(_nameOf(_advance()));
    }
    var arguments = const <FormulaNode>[];
    if (_peekRaw.kind == FormulaTokenKind.less) {
      _advance();
      arguments = _inside(
        FormulaTokenKind.greater,
        () => _separated(FormulaTokenKind.greater, _type),
        ignoreNewlines: true,
        accepted: {FormulaTokenKind.comma},
      );
    }
    return _node(
      FormulaNodeKind.namedType,
      start,
      text: "${path.length}",
      children: [...path, ...arguments],
      last: arguments.lastOrNull ?? path.last,
    );
  }

  FormulaNode _contextFunctionType() {
    final start = _advance().start;
    final context = _parameterList();
    if (_at(FormulaTokenKind.leftParen)) return _functionType(start, context);
    _reportMissing(
      "Expected the function's parameters, as in `context(c: C) () -> Int`",
    );
    return _node(
      FormulaNodeKind.errorType,
      start,
      text: "Expected the function's parameters",
    );
  }

  /// At `(`: the parameters of a function, or a type in brackets.
  FormulaNode _functionType(int start, List<FormulaNode> context) {
    final next = _peekAt(1).kind;
    var parameters = const <FormulaNode>[];
    if (next == FormulaTokenKind.rightParen ||
        (next == FormulaTokenKind.identifier &&
            _peekAt(2).kind == FormulaTokenKind.colon)) {
      parameters = _parameterList();
    } else {
      _advance();
      final inner = _inside(
        FormulaTokenKind.rightParen,
        _type,
        ignoreNewlines: true,
      );
      if (!_at(FormulaTokenKind.arrow)) return inner;
      _report(inner.start, inner.end, _functionNeedsNames);
    }
    _expect(FormulaTokenKind.arrow, "`->` and the function's result");
    final result = _type();
    return _node(
      FormulaNodeKind.functionType,
      start,
      text: "${context.length}",
      children: [...context, ...parameters, result],
      last: result,
    );
  }

  List<FormulaNode> _parameterList() {
    _advance();
    return _inside(
      FormulaTokenKind.rightParen,
      () => _separated(FormulaTokenKind.rightParen, _parameter),
      ignoreNewlines: true,
      accepted: {FormulaTokenKind.comma},
    );
  }

  FormulaNode _parameter() {
    final start = _peek.start;
    final name = _expectName("a name");
    FormulaNode type;
    if (_accept(FormulaTokenKind.colon) != null) {
      type = _type();
    } else {
      _reportMissing("Expected `:` and a type");
      type = FormulaNode(
        FormulaNodeKind.errorType,
        _peek.start,
        _peek.start,
        text: "Expected `:` and a type",
      );
    }
    return _node(
      FormulaNodeKind.parameter,
      start,
      children: [name, type],
      last: type,
    );
  }

  /// A case of a union, `Name` or `Name(field: Type)`.
  FormulaNode _unionCase() {
    final start = _peek.start;
    final name = _expectName("a case name");
    final fields = _peekRaw.kind == FormulaTokenKind.leftParen
        ? _parameterList()
        : const <FormulaNode>[];
    return _node(
      FormulaNodeKind.unionCase,
      start,
      children: [name, ...fields],
      last: fields.lastOrNull ?? name,
    );
  }

  /// A record or a union, `{ member, member }` with commas or newlines between.
  FormulaNode _membersType(
    FormulaNodeKind kind,
    FormulaNode Function() member,
  ) {
    final start = _advance().start;
    _advance();
    final members = _inside(
      FormulaTokenKind.rightBrace,
      () {
        final members = <FormulaNode>[];
        while (true) {
          while (_accept(FormulaTokenKind.comma) != null ||
              (_atLineEnd && !_at(FormulaTokenKind.end))) {
            _skipLineEnds();
          }
          if (_at(FormulaTokenKind.rightBrace) || _at(FormulaTokenKind.end)) {
            return members;
          }
          final before = _index;
          members.add(member());
          if (_index == before) _unexpected("a field");
        }
      },
      ignoreNewlines: false,
      accepted: {FormulaTokenKind.comma},
    );
    return _node(kind, start, children: members, last: members.lastOrNull);
  }
}
