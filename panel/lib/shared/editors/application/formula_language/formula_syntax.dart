import "package:typewriter_panel/typewriter_panel.dart";

/// What a part of a formula is. Types a formula writes have kinds of their own.
enum FormulaNodeKind {
  name,
  literal,

  /// A string with holes, whose children are [chars] and [hole].
  template,
  chars,
  hole,
  member,
  indexing,

  /// The callee, then every [argument], then a trailing [lambda].
  call,
  argument,
  assignment,
  binary,

  /// Two or more comparisons in a row, `0 < x < 10`.
  comparison,
  unary,
  typeTest,
  cast,
  ifElse,
  letCondition,
  when,
  arm,
  isPattern,
  inPattern,
  valuePattern,
  elsePattern,
  block,
  lambda,
  list,

  /// Each key, followed by its value.
  map,
  shorthand,
  error,
  let,

  /// `let name(parameters): result = body`.
  function,
  binding,
  destructuring,
  namedType,
  nullableType,
  functionType,
  recordType,
  unionType,
  errorType,
  parameter,
  unionCase,
}

/// A part of the syntax tree from [start] up to [end], in UTF-16 units.
///
/// A part that does not parse is an error with a problem at its place, so the
/// rest keeps its structure while a person is still typing. The tree says
/// nothing about what a name means; only the Realm knows that.
final class FormulaNode {
  const FormulaNode(
    this.kind,
    this.start,
    this.end, {
    this.text = "",
    this.children = const [],
  });

  final FormulaNodeKind kind;
  final int start;
  final int end;

  /// The name, the operator, or what tells two forms of the same kind apart.
  final String text;
  final List<FormulaNode> children;

  /// This and everything below it, outermost first.
  Iterable<FormulaNode> get everything sync* {
    yield this;
    for (final child in children) {
      yield* child.everything;
    }
  }

  @override
  String toString() {
    final said = text.isEmpty ? kind.name : "${kind.name}(${jsonEncode(text)})";
    final inner = children.isEmpty ? "" : "[${children.join(" ")}]";
    return "$said@$start-$end$inner";
  }
}

/// What the text of a formula can be.
enum FormulaGrammar {
  /// A value.
  expression,

  /// Lines that change stored values.
  changes,

  /// A written type.
  type,
}

/// One text as its tokens, its tree and what is wrong with its syntax.
final class ParsedFormula {
  /// Reads [source]. Never throws: what does not parse is an error in the tree
  /// and a problem.
  factory ParsedFormula(
    String source, {
    FormulaGrammar grammar = FormulaGrammar.expression,
  }) {
    final lexer = FormulaLexer(source);
    final tokens = lexer.tokens();
    final parser = FormulaParser(
      tokens,
      changes: grammar == FormulaGrammar.changes,
    );
    final root = grammar == FormulaGrammar.type
        ? parser.wholeType()
        : parser.formula();
    return ParsedFormula._(
      source: source,
      grammar: grammar,
      tokens: tokens,
      root: root,
      problems: parser.finish(lexer.problems),
      comments: lexer.comments,
      escapes: lexer.escapes,
    );
  }

  const ParsedFormula._({
    required this.source,
    required this.grammar,
    required this.tokens,
    required this.root,
    required this.problems,
    required this.comments,
    required this.escapes,
  });

  final String source;
  final FormulaGrammar grammar;
  final List<FormulaToken> tokens;
  final FormulaNode root;
  final List<FormulaSyntaxProblem> problems;
  final List<({int start, int end})> comments;
  final List<({int start, int end})> escapes;
}
