import "package:typewriter_panel/typewriter_panel.dart";

/// The filter whose value the cursor stands behind.
@immutable
final class OpenSearchFilter {
  const OpenSearchFilter({
    required this.definition,
    required this.partial,
    required this.closed,
    required this.range,
    required this.scope,
  });

  final KeyValueSelectorDefinition definition;

  /// The value so far, without its quotes.
  final String partial;

  /// Whether a quote or a space ends the value.
  final bool closed;

  /// The place of the whole filter in the query.
  final QueryRange range;

  /// The other filters its value has to fit.
  final SearchSelectorExpression? scope;

  /// What to ask a source for when it knows the values of this filter.
  SearchSelectorCompletionRequest? get completionRequest =>
      switch (definition.value) {
        SourceBackedSelectorValue() => SearchSelectorCompletionRequest(
          selectorId: definition.id,
          partial: partial,
          scope: scope,
        ),
        FreeTextSelectorValue() || EnumSelectorValue() => null,
      };
}

/// One query text as a search and its editor understand it.
///
/// The parser takes what follows its first expression as plain words. A person
/// may write words between filters, so the rest is read again until no filter
/// is left. All parts have to match.
final class SearchQueryReading {
  const SearchQueryReading._({
    required this.context,
    required this.selectors,
    required this.used,
    required this.open,
  });

  /// Reads [text] with [definitions]. [open] needs a [cursorOffset].
  factory SearchQueryReading.parse(
    String text, {
    required List<QuerySelectorDefinition> definitions,
    int? cursorOffset,
  }) {
    final query = Query(definitions);
    final definitionsById = {
      for (final definition
          in definitions.whereType<KeyValueSelectorDefinition>())
        definition.id: definition,
    };
    final words = <String>[];
    final parts = <SearchSelectorExpression>[];
    final selectors = <({SearchParsedSelector selector, QueryRange? range})>[];
    final used = <String>{};
    OpenSearchFilter? open;
    int? openPart;

    var start = 0;
    while (true) {
      final rest = text.substring(start);
      final result = query.parse(
        rest,
        cursorOffset: cursorOffset == null || cursorOffset < start
            ? null
            : cursorOffset - start,
      );
      final expression = result.expression;
      if (expression == null) {
        words.add(result.query);
        break;
      }
      words.add(result.queryBefore);

      final found = _openFilter(result, definitionsById, offset: start);
      if (found != null) {
        open = found;
        openPart = parts.length;
      }
      for (final token
          in result.selectors.whereType<QueryLexerKeyValueSelectorToken>()) {
        selectors.add((
          selector: _parsedSelector(token, definitionsById),
          range: switch (token.valueRange) {
            null => null,
            final range => range + start,
          },
        ));
        if (token.range.start + start != found?.range.start) {
          used.add(token.selectorId);
        }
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
      used: Set.unmodifiable(used),
      open: open == null
          ? null
          : OpenSearchFilter(
              definition: open.definition,
              partial: open.partial,
              closed: open.closed,
              range: open.range,
              scope: _all([
                for (final (index, part) in parts.indexed)
                  if (index == openPart) open.scope else _finished(part),
              ]),
            ),
    );
  }

  /// What a source is asked for.
  final SearchQueryContext context;

  /// Every filter in the query with the place of its value.
  final List<({SearchParsedSelector selector, QueryRange? range})> selectors;

  /// The IDs of the filters in the query besides the [open] one.
  final Set<String> used;
  final OpenSearchFilter? open;
}

/// A query text with the cursor where typing goes on.
extension SearchQueryEdits on TextEditingValue {
  SearchQueryReading readQuery(List<QuerySelectorDefinition> definitions) =>
      SearchQueryReading.parse(
        text,
        definitions: definitions,
        cursorOffset: selection.isValid && selection.isCollapsed
            ? selection.extentOffset
            : text.length,
      );

  /// Starts [filter] behind the query, or in the place of [open].
  TextEditingValue startFilter(
    KeyValueSelectorDefinition filter, {
    OpenSearchFilter? open,
  }) => open == null
      ? _ending("${_spaced(text)}${filter.key}")
      : _replace(open.range, filter.key);

  /// Gives [open] its [value] and moves on to the next word.
  TextEditingValue completeFilter(OpenSearchFilter open, String value) {
    final after = text.substring(open.range.end);
    final filled = _replace(
      open.range,
      "${open.definition.key}${_quoted(value)}",
    );
    final at = filled.selection.extentOffset;
    return TextEditingValue(
      text: after.startsWith(" ")
          ? filled.text
          : "${filled.text.substring(0, at)} $after",
      selection: TextSelection.collapsed(offset: at + 1),
    );
  }

  /// Takes [open] out of the query.
  TextEditingValue dropFilter(OpenSearchFilter open) {
    final before = _spaced(text.substring(0, open.range.start));
    return TextEditingValue(
      text: "$before${text.substring(open.range.end).trimLeft()}",
      selection: TextSelection.collapsed(offset: before.length),
    );
  }

  TextEditingValue _replace(QueryRange range, String part) => TextEditingValue(
    text: text.replaceRange(range.start, range.end, part),
    selection: TextSelection.collapsed(offset: range.start + part.length),
  );
}

TextEditingValue _ending(String text) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: text.length),
);

String _spaced(String text) => switch (text.trim()) {
  "" => "",
  final words => "$words ",
};

String _quoted(String value) {
  if (!value.contains(RegExp(r"""[\s'"|&()]"""))) return value;
  final quote = value.contains('"') ? "'" : '"';
  return "$quote$value$quote";
}

OpenSearchFilter? _openFilter(
  QueryParseResult result,
  Map<String, KeyValueSelectorDefinition> definitions, {
  required int offset,
}) {
  final cursor = result.cursorContext;
  if (cursor is! SelectorValueCursorContext) return null;
  final end = (cursor.valueRange ?? cursor.keyRange).end;
  if (cursor.cursorOffset != end) return null;

  final value = cursor.partialValue;
  final quote = quotes.firstWhereOrNull(value.startsWith);
  final closed = quote != null && value.length > 1 && value.endsWith(quote);
  return OpenSearchFilter(
    definition: definitions[cursor.selectorId]!,
    partial: quote == null
        ? value
        : value.substring(1, closed ? value.length - 1 : null),
    closed: closed || result.raw.startsWith(" ", end),
    range: QueryRange(cursor.keyRange.start, end) + offset,
    scope: result.completionRequest(definitions.values.toList())?.scope,
  );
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

/// The filters in [expression] that have a value. One without a value is
/// unfinished and does not narrow the values of another.
SearchSelectorExpression? _finished(SearchSelectorExpression expression) =>
    switch (expression) {
      SearchSelectorLeafExpression(:final selector) =>
        selector.value == null ? null : expression,
      SearchSelectorNotExpression(:final expression) => switch (_finished(
        expression,
      )) {
        null => null,
        final finished => SearchSelectorExpression.not(finished),
      },
      SearchSelectorBinaryExpression(
        :final operator,
        :final left,
        :final right,
      ) =>
        _join(_finished(left), _finished(right), operator),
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
