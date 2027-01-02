import "package:typewriter_panel/typewriter_panel.dart";

/// What a piece of a formula's text is to the person who reads it. Each has its
/// own color.
enum FormulaInk {
  keyword,

  /// `true`, `false` and `null`.
  constant,
  number,
  text,
  escape,

  /// The `${` and `}` around a value in a text.
  hole,

  /// How a value in a text is written, such as `#,###`.
  format,
  comment,
  type,
  function,
  member,

  /// The name of an argument, before its `=`.
  argument,

  /// A name this formula itself introduces, and every use of it.
  local,

  /// Any other name.
  name,
  operator,
  bracket,
  unknown,
}

/// The text from [start] up to [end], which is [ink].
final class InkedSpan {
  const InkedSpan(this.start, this.end, this.ink);

  final int start;
  final int end;
  final FormulaInk ink;
}

/// A bracket and the one that closes it, each from its start up to its end.
final class FormulaPair {
  const FormulaPair(this.open, this.close);

  final TextRange open;
  final TextRange close;
}

/// The call around a place: whose [callee] stands where, and which argument is
/// being written.
final class FormulaCallPlace {
  const FormulaCallPlace({
    required this.callee,
    required this.argument,
    required this.named,
  });

  final TextRange callee;

  /// How many arguments stand before this one.
  final int argument;

  /// The name this argument is given by, or null when its place says it.
  final String? named;
}

/// All the panel itself can say about the text of a formula.
///
/// It is read once from [syntax], and everything an editor draws or does comes
/// from here, so no two parts of the editor disagree about the text. What the
/// names mean is for the Realm to say.
final class FormulaReading {
  FormulaReading(this.syntax) {
    _Names(this).read(syntax.root);
    _flatten(syntax.tokens);
    for (final comment in syntax.comments) {
      _ink(comment.start, comment.end, FormulaInk.comment);
    }
    inks.sort((a, b) => a.start.compareTo(b.start));
  }

  factory FormulaReading.of(
    String source, {
    FormulaGrammar grammar = FormulaGrammar.expression,
  }) => FormulaReading(ParsedFormula(source, grammar: grammar));

  final ParsedFormula syntax;

  /// The pieces with an ink of their own, in the order of the text.
  final List<InkedSpan> inks = [];
  final List<FormulaPair> pairs = [];

  /// Every token in the order of the text, those in holes included. A string
  /// is there as a whole, before what its holes hold.
  final List<FormulaToken> tokens = [];

  final Map<int, FormulaInk> _nameInks = {};

  /// Where a local name is introduced, by the start of each use of it.
  final Map<int, int> _declarations = {};

  /// What a person wrote in each string, without its quotes: the pieces between
  /// its holes.
  final List<List<TextRange>> texts = [];
  final List<TextRange> _strings = [];
  final List<TextRange> _holes = [];

  String get source => syntax.source;

  void _ink(int start, int end, FormulaInk ink) {
    if (end > start) inks.add(InkedSpan(start, end, ink));
  }

  void _flatten(List<FormulaToken> tokens) {
    final open = <FormulaToken>[];
    for (final token in tokens) {
      if (token.kind != FormulaTokenKind.end) this.tokens.add(token);
      if (token.kind == FormulaTokenKind.text) {
        _string(token);
        continue;
      }
      if (_inkOf(token) case final ink?) _ink(token.start, token.end, ink);
      if (token.kind.closer != null) {
        open.add(token);
      } else if (FormulaTokenKind.closers.contains(token.kind)) {
        // A bracket that never closes does not hide the pairs around it.
        final at = open.lastIndexWhere(
          (opener) => opener.kind.closer == token.kind,
        );
        if (at < 0) continue;
        pairs.add(
          FormulaPair(
            TextRange(start: open[at].start, end: open[at].end),
            TextRange(start: token.start, end: token.end),
          ),
        );
        open.length = at;
      }
    }
  }

  FormulaInk? _inkOf(FormulaToken token) => switch (token.kind) {
    FormulaTokenKind.identifier => _nameInks[token.start] ?? FormulaInk.name,
    FormulaTokenKind.integer || FormulaTokenKind.decimal => FormulaInk.number,
    FormulaTokenKind.trueWord ||
    FormulaTokenKind.falseWord ||
    FormulaTokenKind.nullWord => FormulaInk.constant,
    FormulaTokenKind.notIn ||
    FormulaTokenKind.notIs ||
    FormulaTokenKind.safeAs => FormulaInk.keyword,
    FormulaTokenKind.unknown => FormulaInk.unknown,
    FormulaTokenKind.newline || FormulaTokenKind.end => null,
    FormulaTokenKind.comma ||
    FormulaTokenKind.colon ||
    FormulaTokenKind.semicolon => FormulaInk.bracket,
    final kind when kind.keyword != null => FormulaInk.keyword,
    final kind
        when FormulaTokenKind.openers.contains(kind) ||
            FormulaTokenKind.closers.contains(kind) =>
      FormulaInk.bracket,
    _ => FormulaInk.operator,
  };

  void _string(FormulaToken token) {
    _strings.add(TextRange(start: token.start, end: token.end));
    final quote = source.startsWith('"""', token.start) ? 3 : 1;
    final written = <TextRange>[];
    void wrote(int start, int end) {
      if (end > start) written.add(TextRange(start: start, end: end));
    }

    var from = token.start;
    for (final hole in token.pieces.whereType<FormulaHole>()) {
      _chars(from, hole.start);
      wrote(max(from, token.start + quote), hole.start);
      from = hole.end;
      _hole(hole);
    }
    _chars(from, token.end);
    wrote(max(from, token.start + quote), token.end - quote);
    texts.add(written);
  }

  /// Written text, with its escapes apart.
  void _chars(int start, int end) {
    var from = start;
    for (final escape in syntax.escapes) {
      if (escape.start < from || escape.end > end) continue;
      _ink(from, escape.start, FormulaInk.text);
      _ink(escape.start, escape.end, FormulaInk.escape);
      from = escape.end;
    }
    _ink(from, end, FormulaInk.text);
  }

  void _hole(FormulaHole hole) {
    final braced = source.startsWith(r"${", hole.start);
    final inner = hole.start + (braced ? 2 : 1);
    _ink(hole.start, min(inner, hole.end), FormulaInk.hole);
    _holes.add(
      TextRange(start: min(inner, hole.end), end: hole.tokens.last.end),
    );
    _flatten(hole.tokens);
    if (!braced) return;
    final closed = hole.end > inner && source[hole.end - 1] == "}";
    final end = closed ? hole.end - 1 : hole.end;
    if (hole.format != null) {
      _ink(hole.tokens.last.end, end, FormulaInk.format);
    }
    if (!closed) return;
    _ink(end, hole.end, FormulaInk.hole);
    pairs.add(
      FormulaPair(
        TextRange(start: hole.start, end: inner),
        TextRange(start: end, end: hole.end),
      ),
    );
  }

  /// The bracket that touches [offset], and its other half. The one before a
  /// caret goes first, as it is what a person just wrote.
  FormulaPair? pairAt(int offset) {
    FormulaPair? touching(bool Function(TextRange) touches) => pairs
        .firstWhereOrNull((pair) => touches(pair.open) || touches(pair.close));
    return touching((range) => range.end == offset) ??
        touching((range) => range.start == offset);
  }

  /// Whether [offset] is in a written text, and not in a value inside of it.
  bool isInText(int offset) {
    bool holds(TextRange range) => range.start < offset && offset < range.end;
    final string = _strings.where(holds).lastOrNull;
    if (string == null) {
      // Text that never closes still goes on at its end.
      final last = _strings.lastOrNull;
      final token = last == null
          ? null
          : tokens.lastWhere((token) => token.start == last.start);
      return token?.problem != null &&
          token!.end == offset &&
          !_holes.any((hole) => hole.start <= offset && offset <= hole.end);
    }
    return !_holes.any(
      (hole) =>
          hole.start >= string.start &&
          hole.start <= offset &&
          offset <= hole.end,
    );
  }

  bool isInComment(int offset) => syntax.comments.any(
    (comment) =>
        comment.start < offset &&
        (offset < comment.end ||
            offset == comment.end && source.startsWith("//", comment.start)),
  );

  /// The name at [offset], or null when no name touches it.
  FormulaToken? nameAt(int offset) => tokens.firstWhereOrNull(
    (token) =>
        token.kind == FormulaTokenKind.identifier &&
        token.start <= offset &&
        offset <= token.end,
  );

  /// Every place that means the same as the name at [offset], itself included.
  /// Empty where no name is.
  ///
  /// Two uses of a name the formula introduces mean the same when they are
  /// introduced at the same place, so a name that hides another is apart.
  List<TextRange> sameAs(int offset) {
    final name = nameAt(offset);
    if (name == null) return const [];
    final ink = _nameInks[name.start] ?? FormulaInk.name;
    final declared = _declarations[name.start];
    return [
      for (final token in tokens)
        if (token.kind == FormulaTokenKind.identifier &&
            token.text == name.text &&
            (_nameInks[token.start] ?? FormulaInk.name) == ink &&
            _declarations[token.start] == declared)
          TextRange(start: token.start, end: token.end),
    ];
  }

  /// The call whose arguments [offset] is among, or null outside of any.
  FormulaCallPlace? callAt(int offset) {
    if (isInText(offset)) return null;
    final hole = _holes.lastWhereOrNull(
      (hole) => hole.start <= offset && offset <= hole.end,
    );
    final open = <_OpenBracket>[];
    FormulaToken? before;
    for (final token in tokens) {
      if (hole != null && token.start < hole.start) continue;
      if (token.end > offset) break;
      if (token.kind.closer != null) {
        final calls =
            token.kind == FormulaTokenKind.leftParen &&
            before?.kind == FormulaTokenKind.identifier &&
            before!.end == token.start;
        open.add(_OpenBracket(token.kind, calls ? before : null));
      } else if (FormulaTokenKind.closers.contains(token.kind)) {
        final at = open.lastIndexWhere((it) => it.kind.closer == token.kind);
        if (at >= 0) open.length = at;
      } else if (token.kind == FormulaTokenKind.comma) {
        open.lastOrNull?.next();
      } else if (token.kind == FormulaTokenKind.assign) {
        open.lastOrNull?.named = before?.text;
      }
      before = token;
    }
    final call = open.lastOrNull;
    final callee = call?.callee;
    return callee == null
        ? null
        : FormulaCallPlace(
            callee: TextRange(start: callee.start, end: callee.end),
            argument: call!.commas,
            named: call.named,
          );
  }
}

final class _OpenBracket {
  _OpenBracket(this.kind, this.callee);

  final FormulaTokenKind kind;

  /// The name of the function this calls, or null when it calls none.
  final FormulaToken? callee;
  int commas = 0;
  String? named;

  void next() {
    commas++;
    named = null;
  }
}

/// The names a part of a formula can use, by where each is introduced.
final class _Scope {
  _Scope([this.outer]);

  final _Scope? outer;
  final Map<String, int> names = {};

  int? find(String name) => names[name] ?? outer?.find(name);
}

/// Tells what each name of a formula is from where it stands.
final class _Names {
  _Names(this.reading);

  final FormulaReading reading;

  void read(FormulaNode root) => _read(root, _Scope());

  void _mark(FormulaNode name, FormulaInk ink) =>
      reading._nameInks[name.start] = ink;

  void _introduce(FormulaNode name, _Scope scope) {
    if (name.text.isEmpty) return;
    _mark(name, FormulaInk.local);
    reading._declarations[name.start] = name.start;
    scope.names[name.text] = name.start;
  }

  /// Introduces the names of a binding or a parameter into [scope].
  void _bind(FormulaNode binding, _Scope scope) {
    switch (binding.kind) {
      case FormulaNodeKind.destructuring:
        for (final part in binding.children) {
          _bind(part, scope);
        }
      case FormulaNodeKind.binding || FormulaNodeKind.parameter:
        final [name, ...types] = binding.children;
        _readAll(types, scope);
        _introduce(name, scope);
      default:
        _read(binding, scope);
    }
  }

  void _readAll(Iterable<FormulaNode> nodes, _Scope scope) {
    for (final node in nodes) {
      _read(node, scope);
    }
  }

  void _read(FormulaNode node, _Scope scope) {
    final children = node.children;
    switch (node.kind) {
      case FormulaNodeKind.name:
        final declared = scope.find(node.text);
        if (declared == null) {
          if (_capital.hasMatch(node.text)) _mark(node, FormulaInk.type);
          return;
        }
        _mark(node, FormulaInk.local);
        if (declared >= 0) reading._declarations[node.start] = declared;
      case FormulaNodeKind.member:
        _read(children.first, scope);
        _mark(children.last, FormulaInk.member);
      case FormulaNodeKind.shorthand:
        for (final name in children) {
          _mark(name, FormulaInk.member);
        }
      case FormulaNodeKind.call:
        _call(node, scope);
      case FormulaNodeKind.argument:
        if (children.length > 1) _mark(children.first, FormulaInk.argument);
        _read(children.last, scope);
      case FormulaNodeKind.block:
        final inner = _Scope(scope);
        for (final line in children) {
          _line(line, inner);
        }
      case FormulaNodeKind.let || FormulaNodeKind.function:
        _line(node, _Scope(scope));
      case FormulaNodeKind.lambda:
        final inner = _Scope(scope);
        final parameters = children.sublist(0, children.length - 1);
        if (parameters.isEmpty) inner.names["it"] = -1;
        for (final parameter in parameters) {
          _bind(parameter, inner);
        }
        _read(children.last, inner);
      case FormulaNodeKind.ifElse:
        final inner = _Scope(scope);
        _condition(children.first, inner);
        _read(children[1], inner);
        _readAll(children.skip(2), scope);
      case FormulaNodeKind.when:
        final inner = _Scope(scope);
        for (final child in children) {
          _condition(child, inner);
        }
      case FormulaNodeKind.arm:
        final inner = _Scope(scope);
        for (final child in children) {
          if (child.kind != FormulaNodeKind.isPattern) {
            _read(child, inner);
            continue;
          }
          _read(child.children.first, inner);
          for (final binding in child.children.skip(1)) {
            _bind(binding, inner);
          }
        }
      case FormulaNodeKind.namedType:
        final path = int.parse(node.text);
        for (final name in children.take(path)) {
          _mark(name, FormulaInk.type);
        }
        _readAll(children.skip(path), scope);
      case FormulaNodeKind.unionCase:
        _mark(children.first, FormulaInk.type);
        _readAll(children.skip(1), scope);
      case FormulaNodeKind.parameter:
        _mark(children.first, FormulaInk.member);
        _readAll(children.skip(1), scope);
      default:
        _readAll(children, scope);
    }
  }

  void _call(FormulaNode node, _Scope scope) {
    final callee = node.children.first;
    _read(callee, scope);
    final name = callee.kind == FormulaNodeKind.member
        ? callee.children.last
        : callee;
    final local = reading._nameInks[name.start] == FormulaInk.local;
    if (name.kind == FormulaNodeKind.name && !local) {
      // A type is called to make a value of it, and starts with a capital.
      final capital = _capital.hasMatch(name.text);
      _mark(name, capital ? FormulaInk.type : FormulaInk.function);
    }
    _readAll(node.children.skip(1), scope);
  }

  static final _capital = RegExp(r"^\p{Lu}", unicode: true);

  /// A line sees the names of the lines before it, and not its own.
  void _line(FormulaNode line, _Scope scope) {
    switch (line.kind) {
      case FormulaNodeKind.let:
        final [binding, ...values] = line.children;
        _readAll(values, scope);
        _bind(binding, scope);
      case FormulaNodeKind.function:
        _introduce(line.children.first, scope);
        final inner = _Scope(scope);
        for (final child in line.children.skip(1)) {
          child.kind == FormulaNodeKind.parameter
              ? _bind(child, inner)
              : _read(child, inner);
        }
      default:
        _read(line, scope);
    }
  }

  void _condition(FormulaNode condition, _Scope scope) {
    if (condition.kind != FormulaNodeKind.letCondition) {
      return _read(condition, scope);
    }
    _read(condition.children.last, scope);
    _bind(condition.children.first, scope);
  }
}
