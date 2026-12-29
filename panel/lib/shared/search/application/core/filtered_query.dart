import "package:typewriter_panel/typewriter_panel.dart";

/// A finished filter of a query.
@immutable
final class SearchFilter {
  const SearchFilter(this.definition, this.value);

  final KeyValueSelectorDefinition definition;
  final SearchFilterValue value;

  /// The filter in the query language.
  String get text => "${definition.key}${_quoted(value.text)}";

  bool _sameAs(SearchFilter other) =>
      definition.id == other.definition.id &&
      value.text.toLowerCase() == other.value.text.toLowerCase();

  @override
  bool operator ==(Object other) =>
      other is SearchFilter &&
      other.definition == definition &&
      other.value == value;

  @override
  int get hashCode => Object.hash(definition, value);
}

/// A filter that still needs its value, with what was typed of it.
@immutable
final class SearchFilterDraft {
  const SearchFilterDraft(this.definition, {this.typed = ""});

  final KeyValueSelectorDefinition definition;
  final String typed;

  String? get _quote => quotes.firstWhereOrNull(typed.startsWith);

  /// What was typed, without the quotes the query language needs.
  String get partial => switch (_quote) {
    null => typed,
    final quote => typed.substring(1).split(quote).first,
  };

  /// The value [typed] already names, with the words that follow it.
  ///
  /// A space ends a value like it does in the query language, unless one of
  /// [values] goes on with it. Without [values] any text is one.
  ({SearchFilterValue value, String rest})? settle(
    List<SearchFilterValue>? values,
  ) {
    SearchFilterValue? named(String text) => values == null
        ? SearchFilterValue(text)
        : values.firstWhereOrNull(
            (value) => value.text.toLowerCase() == text.toLowerCase(),
          );
    if (_quote case final quote?) {
      final end = typed.indexOf(quote, 1);
      final value = end > 1 ? named(partial) : null;
      return value == null
          ? null
          : (value: value, rest: typed.substring(end + 1).trimLeft());
    }
    final open = typed.toLowerCase();
    if (values?.any((value) => value.text.toLowerCase().contains(open)) ??
        false) {
      return null;
    }
    final ends = [
      for (var index = 1; index < typed.length; index++)
        if (typed[index] == " ") index,
    ];
    for (final end in values == null ? ends : ends.reversed) {
      final text = typed.substring(0, end).trim();
      final value = text.isEmpty ? null : named(text);
      if (value != null) {
        return (value: value, rest: typed.substring(end).trimLeft());
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is SearchFilterDraft &&
      other.definition == definition &&
      other.typed == typed;

  @override
  int get hashCode => Object.hash(definition, typed);
}

/// A query as a person edits it: its filters, at most one unfinished filter
/// and the words.
///
/// Whatever way a filter was made, typed or picked, it is the same
/// [SearchFilter]. [text] is the whole in the query language. Filters that are
/// joined by more than "and" stay in [words] as they were written.
@immutable
final class FilteredQuery {
  const FilteredQuery({this.filters = const [], this.words = "", this.draft});

  factory FilteredQuery.parse(
    String text,
    List<QuerySelectorDefinition> definitions,
  ) => const FilteredQuery().typed(text, definitions);

  final List<SearchFilter> filters;
  final String words;
  final SearchFilterDraft? draft;

  /// What the field holds: the value of the [draft], or else the [words].
  String get field => draft?.typed ?? words;

  /// The query to search for, without the [draft].
  String get text {
    final rest = words.trim();
    return [
      for (final filter in filters) filter.text,
      if (filters.isEmpty) words else if (rest.isNotEmpty) rest,
    ].join(" ");
  }

  /// The filters besides one the [draft] is about to replace.
  List<SearchFilter> get kept => [
    for (final filter in filters)
      if (!_replacedBy(draft?.definition, filter)) filter,
  ];

  bool uses(KeyValueSelectorDefinition definition) =>
      filters.any((filter) => filter.definition.id == definition.id);

  /// What to ask a source for when it knows the values of the [draft].
  ///
  /// It asks with the first word only, since the words behind it may turn out
  /// not to belong to the value.
  SearchSelectorCompletionRequest? get completionRequest => switch (draft) {
    SearchFilterDraft(:final definition, :final partial)
        when definition.value is SourceBackedSelectorValue =>
      SearchSelectorCompletionRequest(
        selectorId: definition.id,
        partial: partial.trimLeft().split(" ").first,
        scope: kept.isEmpty
            ? null
            : kept
                  .map<SearchSelectorExpression>(
                    (filter) => SearchSelectorExpression.leaf(
                      SearchParsedSelector(
                        selectorId: filter.definition.id,
                        key: filter.definition.key,
                        value: filter.value.text,
                      ),
                    ),
                  )
                  .reduce(
                    (left, right) => SearchSelectorExpression.binary(
                      operator: SearchSelectorOperator.and,
                      left: left,
                      right: right,
                    ),
                  ),
      ),
    _ => null,
  };

  /// This query with [text] in its field. A filter written there becomes one
  /// of the [filters], or the [draft] while it has no value.
  FilteredQuery typed(String text, List<QuerySelectorDefinition> definitions) {
    if (draft case final draft?) {
      return _with(draft: SearchFilterDraft(draft.definition, typed: text));
    }
    final context = SearchQueryReading.parse(
      text,
      definitions: definitions,
    ).context;
    if (context.selectors.isEmpty || !_onlyAnd(context.selectorExpression)) {
      return _with(words: text);
    }
    var next = _with(words: _spaced(context.normalizedQuery));
    KeyValueSelectorDefinition? unfinished;
    for (final selector in context.selectors) {
      final definition = definitions
          .whereType<KeyValueSelectorDefinition>()
          .firstWhere((definition) => definition.id == selector.selectorId);
      if (selector.value case final value?) {
        next = next._adding(definition, SearchFilterValue(value));
      } else {
        unfinished = definition;
      }
    }
    return unfinished == null ? next : next.start(unfinished);
  }

  /// Asks for the value of [definition], unless it can only have one.
  FilteredQuery start(KeyValueSelectorDefinition definition) =>
      switch (definition.value.onlyValue) {
        final value? => _adding(definition, SearchFilterValue(value)),
        null => _with(draft: SearchFilterDraft(definition)),
      };

  /// Starts [definition], or takes it out when it is on already and has no
  /// other value to choose.
  FilteredQuery toggle(KeyValueSelectorDefinition definition) {
    final used = filters.firstWhereOrNull(
      (filter) => filter.definition.id == definition.id,
    );
    return used != null && definition.value.onlyValue != null
        ? without(used)
        : start(definition);
  }

  /// The first of [definitions] whose name the last word begins, and that is
  /// not used yet.
  ({KeyValueSelectorDefinition definition, String missing})? completion(
    List<QuerySelectorDefinition> definitions,
  ) {
    if (draft != null) return null;
    final begun = _lastWord.stringMatch(words)?.toLowerCase();
    if (begun == null) return null;
    for (final definition
        in definitions.whereType<KeyValueSelectorDefinition>()) {
      if (uses(definition)) continue;
      for (final name in {definition.key, definition.label}) {
        if (name == definition.key && definition.word.isEmpty) continue;
        if (!name.toLowerCase().startsWith(begun)) continue;
        return (definition: definition, missing: name.substring(begun.length));
      }
    }
    return null;
  }

  /// Starts [definition] in the place of the last word, which named it.
  FilteredQuery startNamed(KeyValueSelectorDefinition definition) =>
      _with(words: _spaced(words.replaceFirst(_lastWord, "")))
          .start(definition);

  /// Finishes the [draft] with [value], and goes on typing words before
  /// [rest].
  FilteredQuery complete(SearchFilterValue value, {String rest = ""}) =>
      FilteredQuery(
        filters: filters,
        words: "${_spaced(words)}$rest",
      )._adding(draft!.definition, value);

  FilteredQuery withoutDraft() => FilteredQuery(filters: filters, words: words);

  FilteredQuery without(SearchFilter filter) => _with(
    filters: [
      for (final other in filters)
        if (other != filter) other,
    ],
  );

  /// The [words] in every place.
  FilteredQuery everywhere() => FilteredQuery(words: words);

  FilteredQuery _with({
    List<SearchFilter>? filters,
    String? words,
    SearchFilterDraft? draft,
  }) => FilteredQuery(
    filters: filters ?? this.filters,
    words: words ?? this.words,
    draft: draft ?? this.draft,
  );

  /// Puts the filter in the place of the one it replaces, or else last.
  FilteredQuery _adding(
    KeyValueSelectorDefinition definition,
    SearchFilterValue value,
  ) {
    final added = SearchFilter(definition, value);
    final at = filters.indexWhere(
      (filter) => _replacedBy(definition, filter) || filter._sameAs(added),
    );
    final next = [...filters];
    if (at < 0) {
      next.add(added);
    } else {
      next[at] = added;
    }
    return _with(filters: next);
  }

  @override
  bool operator ==(Object other) =>
      other is FilteredQuery &&
      listEquals(other.filters, filters) &&
      other.words == words &&
      other.draft == draft;

  @override
  int get hashCode => Object.hash(Object.hashAll(filters), words, draft);
}

final _lastWord = RegExp(r"\S+$");

bool _replacedBy(KeyValueSelectorDefinition? definition, SearchFilter filter) =>
    definition != null &&
    definition.multiplicity == QueryMultiplicity.single &&
    filter.definition.id == definition.id;

bool _onlyAnd(SearchSelectorExpression? expression) => switch (expression) {
  null || SearchSelectorLeafExpression() => true,
  SearchSelectorNotExpression() => false,
  SearchSelectorBinaryExpression(:final operator, :final left, :final right) =>
    operator == SearchSelectorOperator.and && _onlyAnd(left) && _onlyAnd(right),
};

String _spaced(String text) => switch (text.trim()) {
  "" => "",
  final words => "$words ",
};

String _quoted(String value) {
  if (!value.contains(RegExp(r"""[\s'"|&()]"""))) return value;
  final quote = value.contains('"') ? "'" : '"';
  return "$quote$value$quote";
}
