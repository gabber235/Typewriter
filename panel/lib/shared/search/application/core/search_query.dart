import "package:typewriter_panel/typewriter_panel.dart";

/// One query text as a search and its editor understand it.
///
/// The parser takes what follows its first expression as plain words. A person
/// may write words between filters, so the rest is read again until no filter
/// is left. All parts have to match.
final class SearchQueryReading {
  const SearchQueryReading._({required this.context, required this.selectors});

  /// Reads [text] with [definitions].
  factory SearchQueryReading.parse(
    String text, {
    required List<QuerySelectorDefinition> definitions,
  }) {
    final query = QueryEngine(definitions);
    final definitionsById = {
      for (final definition
          in definitions.whereType<KeyValueSelectorDefinition>())
        definition.id: definition,
    };
    final words = <String>[];
    final parts = <SearchSelectorExpression>[];
    final selectors = <({SearchParsedSelector selector, QueryRange? range})>[];

    var start = 0;
    while (true) {
      final rest = text.substring(start);
      final result = query.parse(rest);
      final expression = result.expression;
      if (expression == null) {
        words.add(result.query);
        break;
      }
      words.add(result.queryBefore);

      for (final token
          in result.selectors.whereType<QueryLexerKeyValueSelectorToken>()) {
        selectors.add((
          selector: _parsedSelector(token, definitionsById),
          range: switch (token.valueRange) {
            null => null,
            final range => range + start,
          },
        ));
      }
      parts.add(_expressionOf(expression, definitionsById));
      if (result.queryAfter.isEmpty) break;
      start += rest.trimRight().length - result.queryAfter.length;
    }

    final normalizedQuery = words
        .join(" ")
        .trim()
        .replaceAll(RegExp(r"\s+"), " ");
    return SearchQueryReading._(
      context: SearchQueryContext(
        normalizedQuery: normalizedQuery,
        terms: _searchTerms(normalizedQuery),
        selectors: [for (final entry in selectors) entry.selector],
        selectorExpression: _all(parts),
      ),
      selectors: List.unmodifiable(selectors),
    );
  }

  /// What a source is asked for.
  final SearchQueryContext context;

  /// Every filter in the query with the place of its value.
  final List<({SearchParsedSelector selector, QueryRange? range})> selectors;
}

SearchParsedSelector _parsedSelector(
  QueryLexerKeyValueSelectorToken token,
  Map<String, KeyValueSelectorDefinition> definitions,
) => SearchParsedSelector(
  selectorId: token.selectorId,
  key: definitions[token.selectorId]!.key,
  value: token.value,
);

SearchSelectorExpression _expressionOf(
  QueryLexerToken token,
  Map<String, KeyValueSelectorDefinition> definitions,
) => switch (token) {
  QueryLexerKeyValueSelectorToken() => SearchSelectorExpression.leaf(
    _parsedSelector(token, definitions),
  ),
  QueryLexerNegationToken(:final token) => SearchSelectorExpression.not(
    _expressionOf(token, definitions),
  ),
  QueryLexerOperatorToken(:final type, :final left, :final right) =>
    SearchSelectorExpression.binary(
      operator: switch (type) {
        QueryLexerOperatorType.and => SearchSelectorOperator.and,
        QueryLexerOperatorType.or => SearchSelectorOperator.or,
      },
      left: _expressionOf(left, definitions),
      right: _expressionOf(right, definitions),
    ),
};

SearchSelectorExpression? _all(Iterable<SearchSelectorExpression?> parts) =>
    parts.fold(
      null,
      (left, right) => _join(left, right, SearchSelectorOperator.and),
    );

SearchSelectorExpression? _join(
  SearchSelectorExpression? left,
  SearchSelectorExpression? right,
  SearchSelectorOperator operator,
) {
  if (left == null) return right;
  if (right == null) return left;
  return SearchSelectorExpression.binary(
    operator: operator,
    left: left,
    right: right,
  );
}

final _searchTermPattern = RegExp(r"[\p{L}\p{N}_]+", unicode: true);

List<String> _searchTerms(String query) => _searchTermPattern
    .allMatches(query.toLowerCase())
    .map((match) => match.group(0)!)
    .take(12)
    .toSet()
    .toList(growable: false);
