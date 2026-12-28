import "package:typewriter_panel/typewriter_panel.dart";

/// Placement of an operator in the query grammar.
enum QueryOperatorType { prefix, group }

/// Supported textual and symbolic query operators.
enum QueryOperator {
  and(["AND", "&&"], type: .group),
  or(["OR", "||"], type: .group),
  not(["NOT", "!"], type: .prefix);

  const QueryOperator(this.tokens, {required this.type});
  final List<String> tokens;
  final QueryOperatorType type;

  static List<String> allTokens([List<QueryOperatorType>? types]) => values
      .where((type) => types == null || types.contains(type.type))
      .expand((type) => type.tokens)
      .toList(growable: false);
}

/// Severity presented to the query editor.
enum QuerySeverity { warning, error }

/// Stable categories for parse and validation diagnostics.
enum QueryIssueCode {
  missingSelectorValue,
  invalidSelectorValue,

  unexpectedToken,
  unclosedQuote,
  multiplicityViolation,
}

/// A diagnostic tied to a query range when the parser can identify one.
class QueryParseIssue {
  const QueryParseIssue({
    required this.code,
    required this.severity,
    required this.message,
    this.range,
  });

  final QueryIssueCode code;
  final QuerySeverity severity;
  final String message;
  final QueryRange? range;
}

/// Complete parse output shared by search execution and query editing.
///
/// [query] is the free text sent to sources. [expression] and [selectors]
/// retain structured selector semantics. [issues] reports recoverable input
/// problems without preventing the editor from showing partial results.
class QueryParseResult {
  const QueryParseResult({
    required this.query,
    required this.queryBefore,
    required this.queryAfter,
    required this.raw,
    required this.expression,
    required this.tokens,
    required this.selectors,
    required this.issues,
  });

  factory QueryParseResult.empty() => const QueryParseResult(
    query: "",
    queryBefore: "",
    queryAfter: "",
    raw: "",
    expression: null,
    tokens: <QueryLexerToken>[],
    selectors: <QueryLexerSelectorToken>[],
    issues: <QueryParseIssue>[],
  );

  /// Non selector text remainder, normalized from queryBefore and queryAfter.
  final String query;

  /// Non selector text that appears before the parsed expression.
  final String queryBefore;

  /// Non selector text that appears after the parsed expression.
  final String queryAfter;

  /// Original raw input string before parsing.
  final String raw;

  /// Structured selector expression, if the input contains one.
  final QueryLexerToken? expression;

  /// Flattened tokens in source order, including operator nodes.
  final List<QueryLexerToken> tokens;

  /// Selector occurrences extracted from [tokens].
  final List<QueryLexerSelectorToken> selectors;

  /// Syntax and selector validation diagnostics.
  final List<QueryParseIssue> issues;

  @override
  String toString() {
    return "QueryParseResult(query: '$query', queryBefore: '$queryBefore', queryAfter: '$queryAfter', raw: '$raw', expression: $expression, tokens: $tokens, selectors: $selectors, issues: $issues)";
  }
}
