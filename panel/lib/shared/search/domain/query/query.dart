import "package:typewriter_panel/typewriter_panel.dart";

export "query_expression.dart";
export "query_lexer.dart";
export "query_models.dart";
export "query_selector.dart";
export "query_spans.dart";

/// Parses search input against the selector definitions currently available.
///
/// Parsing returns both the normalized free text sent to sources and the
/// selector expression used for structured filtering.
class QueryEngine {
  QueryEngine(List<QuerySelectorDefinition> selectors)
    : selectors = List.unmodifiable(selectors),
      lexer = QueryLexer(selectors);

  final List<QuerySelectorDefinition> selectors;
  final QueryLexer lexer;

  /// Parses [input].
  QueryParseResult parse(String input) {
    if (input.trim().isEmpty) return QueryParseResult.empty();

    final result = lexer.tokenize(input);
    final tokens = result.expression?.flatten() ?? <QueryLexerToken>[];
    final issues = tokens.expand((token) => token.issues).toList()
      ..addAll(_booleanFreeTextIssues(input, result, this.selectors));
    final selectors = tokens.whereType<QueryLexerSelectorToken>().toList();

    final selectorsById = selectors.groupListsBy((s) => s.selectorId);

    for (final selector in this.selectors) {
      final sel = selectorsById[selector.id];
      if (sel == null) {
        continue;
      }
      final i = selector.validate(sel);
      issues.addAll(i);
    }

    return QueryParseResult(
      query: result.query,
      queryBefore: result.queryBefore,
      queryAfter: result.queryAfter,
      raw: result.raw,
      expression: result.expression,
      tokens: List.unmodifiable(tokens),
      selectors: List.unmodifiable(selectors),
      issues: List.unmodifiable(issues),
    );
  }
}

List<QueryParseIssue> _booleanFreeTextIssues(
  String input,
  QueryLexerResult result,
  List<QuerySelectorDefinition> selectors,
) {
  if (result.expression == null) return const [];
  final issues = <QueryParseIssue>[];
  final trailing = RegExp(
    r"^(?:AND\b|OR\b|&&|\|\|)\s+(.+)$",
    caseSensitive: false,
  ).firstMatch(result.queryAfter);
  if (trailing != null &&
      !_couldBecomeSelectorOperand(trailing.group(1)!, selectors)) {
    final start = input.lastIndexOf(result.queryAfter);
    issues.add(
      QueryParseIssue(
        code: QueryIssueCode.unexpectedToken,
        severity: QuerySeverity.error,
        message: "Boolean operators can only combine selectors",
        range: QueryRange(start, start + trailing.end),
      ),
    );
  }

  final leading = RegExp(
    r"^(.+?)\s+(?:AND\b|OR\b|&&|\|\|)$",
    caseSensitive: false,
  ).firstMatch(result.queryBefore);
  if (leading != null &&
      !_couldBecomeSelectorOperand(leading.group(1)!, selectors)) {
    final start = input.indexOf(result.queryBefore) + leading.start;
    issues.add(
      QueryParseIssue(
        code: QueryIssueCode.unexpectedToken,
        severity: QuerySeverity.error,
        message: "Boolean operators can only combine selectors",
        range: QueryRange(start, start + leading.group(0)!.length),
      ),
    );
  }
  return issues;
}

bool _couldBecomeSelectorOperand(
  String input,
  List<QuerySelectorDefinition> selectors,
) {
  var candidate = input.trimLeft();
  while (true) {
    final prefix = RegExp(
      r"^(?:(?:NOT\b|!)\s*|\(\s*)",
      caseSensitive: false,
    ).firstMatch(candidate);
    if (prefix == null) break;
    candidate = candidate.substring(prefix.end);
  }
  if (candidate.isEmpty) return true;
  return selectors.any((selector) {
    final key = switch (selector) {
      KeyValueSelectorDefinition(:final key) => key,
    };
    return selector.caseSensitive
        ? key.startsWith(candidate)
        : key.toLowerCase().startsWith(candidate.toLowerCase());
  });
}
