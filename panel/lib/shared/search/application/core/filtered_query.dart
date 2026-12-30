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
    if (_quote case final quote?) {
      final end = typed.indexOf(quote, 1);
      final value = end > 1 ? named(partial, values) : null;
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
      final value = text.isEmpty ? null : named(text, values);
      if (value != null) {
        return (value: value, rest: typed.substring(end).trimLeft());
      }
    }
    return null;
  }

  /// The one of [values] that is called [text], or any text without them.
  static SearchFilterValue? named(
    String text,
    List<SearchFilterValue>? values,
  ) => text.isEmpty
      ? null
      : values == null
      ? SearchFilterValue(text)
      : values.firstWhereOrNull(
          (value) => value.text.toLowerCase() == text.toLowerCase(),
        );

  @override
  bool operator ==(Object other) =>
      other is SearchFilterDraft &&
      other.definition == definition &&
      other.typed == typed;

  @override
  int get hashCode => Object.hash(definition, typed);
}

/// A query as a person edits it, in the order it was typed.
///
/// The [field] holds the words, operators and brackets as they are, and one
/// character for every finished filter, so the cursor steps over a filter and
/// Backspace takes it out like a letter. Whatever way a filter was made, typed
/// or picked, it is the same [SearchFilter]. [text] is the whole in the query
/// language.
final class FilteredQuery {
  FilteredQuery(
    this.definitions, {
    this.field = "",
    int? cursor,
    this.marks = const {},
  }) : cursor = cursor ?? field.length;

  factory FilteredQuery.parse(
    String text,
    List<QuerySelectorDefinition> definitions,
  ) => FilteredQuery(definitions).typed(text);

  final List<QuerySelectorDefinition> definitions;
  final String field;

  /// Where the cursor stands in the [field], or where a selection ends.
  final int cursor;

  /// The filter every character of its own stands for. Those that left stay,
  /// for a person who takes the last step back.
  final Map<String, SearchFilter> marks;

  /// The [draft] with its place, from its name up to the end of its value.
  late final ({SearchFilterDraft draft, TextRange range})? _open = _findOpen();

  /// The filter that is being filled in, which is the one the cursor is in.
  SearchFilterDraft? get draft => _open?.draft;

  late final SearchQueryReading reading = SearchQueryReading.parse(
    field,
    definitions: definitions,
    marks: marks,
    open: _open?.range ?? TextRange.empty,
    cursor: cursor,
  );

  ({SearchFilterDraft draft, TextRange range})? _findOpen() {
    final written = SearchQueryReading.parse(
      field,
      definitions: definitions,
      marks: marks,
      cursor: cursor,
    ).pieces;
    final piece = written.lastWhereOrNull(
      (piece) =>
          piece.filter != null &&
          !marks.containsKey(field[piece.start]) &&
          piece.start + piece.filter!.definition.key.length <= cursor,
    );
    if (piece == null) return null;
    final definition = piece.filter!.definition;
    final from = piece.start + definition.key.length;
    final typed = field.substring(from, cursor);
    final quote = quotes.firstWhereOrNull(typed.startsWith);
    final bare = quote == null ? typed : typed.split(quote).skip(2).join(quote);
    if (bare.split("").any(_endsValue)) return null;
    var end = cursor;
    while (end < field.length &&
        !_endsValue(field[end]) &&
        field[end].trim().isNotEmpty) {
      end++;
    }
    return (
      draft: SearchFilterDraft(definition, typed: field.substring(from, end)),
      range: TextRange(start: piece.start, end: end),
    );
  }

  bool _endsValue(String char) =>
      marks.containsKey(char) || "()&|".contains(char);

  /// The finished filters, from left to right.
  List<SearchFilter> get filters => [
    for (final char in field.split("")) ?marks[char],
  ];

  /// The query to search for, without what is unfinished.
  String get text {
    final parts = StringBuffer();
    var at = 0;
    for (final range in reading.unfinished) {
      parts.write(field.substring(at, range.start));
      at = range.end;
    }
    parts.write(field.substring(at));
    return written(parts.toString());
  }

  /// [part] of the [field] in the query language.
  String written(String part) {
    final text = StringBuffer();
    var last = " ";
    for (final char in part.split("")) {
      final filter = marks[char];
      final apart = filter == null
          ? marks.containsKey(last) && !_nextToFilter.contains(char)
          : !_beforeFilter.contains(last);
      if (apart) text.write(" ");
      text.write(filter?.text ?? char);
      last = char;
    }
    return text.toString();
  }

  /// The filters the query asks for on their own, besides one the [draft] is
  /// about to replace.
  List<SearchFilter> get _alone => [
    for (final piece in reading.pieces)
      if (piece.isAlone && !_replaces(draft?.definition, _markAt(piece.start)!))
        _markAt(piece.start)!,
  ];

  SearchFilter? _markAt(int at) => marks[field[at]];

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
        scope: _alone.isEmpty
            ? null
            : _alone
                  .map<SearchSelectorExpression>(
                    (filter) => SearchSelectorExpression.leaf(
                      QueryFilterText(
                        filter.definition,
                        filter.value.text,
                      ).selector,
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

  /// This query with [text] in its field. A filter that comes in with its value,
  /// such as one that was pasted, is finished at once. When the text ends the
  /// [draft], such as with a bracket, its value is [left], if it has one.
  FilteredQuery typed(String text, {int? cursor, SearchFilterValue? left}) {
    var start = 0;
    final shorter = min(text.length, field.length);
    while (start < shorter && text[start] == field[start]) {
      start++;
    }
    var after = 0;
    while (after < shorter - start &&
        text[text.length - 1 - after] == field[field.length - 1 - after]) {
      after++;
    }
    final end = text.length - after;
    final at = cursor ?? text.length;
    // Read as the query language, a filter has the value written behind it.
    final written = SearchQueryReading.parse(
      _withoutMarks(text),
      definitions: definitions,
    ).pieces;
    var next = _with(text, at);
    for (final piece in written.reversed) {
      if (piece.filter case QueryFilterText(:final definition, :final value?)
          when piece.start >= start && piece.end <= end) {
        next = next._put(
          TextRange(start: piece.start, end: piece.end),
          SearchFilter(definition, SearchFilterValue(value)),
        );
      }
    }
    final range = _open?.range;
    return left == null ||
            range == null ||
            start < range.end ||
            next.draft != null
        ? next
        : next._put(range, SearchFilter(draft!.definition, left));
  }

  /// [text] with a sign that ends every word in the place of its filters.
  String _withoutMarks(String text) => [
    for (final char in text.split(""))
      if (marks.containsKey(char)) "&" else char,
  ].join();

  FilteredQuery _with(String field, int cursor) => FilteredQuery(
    definitions,
    field: field,
    cursor: cursor.clamp(0, field.length),
    marks: marks,
  );

  /// Puts [text] in the place of [range], with the cursor behind it when it was
  /// there.
  FilteredQuery _replace(TextRange range, String text) => _with(
    field.replaceRange(range.start, range.end, text),
    cursor <= range.start
        ? cursor
        : range.start + text.length + max(0, cursor - range.end),
  );

  FilteredQuery _put(TextRange range, SearchFilter filter) {
    final known = marks.length < _markCount
        ? marks
        : {
            for (final MapEntry(:key, :value) in marks.entries)
              if (field.contains(key)) key: value,
          };
    var code = _firstMark + known.length;
    while (known.containsKey(String.fromCharCode(code))) {
      code = code == _firstMark ? _firstMark + _markCount : code - 1;
    }
    final mark = String.fromCharCode(code);
    final next = _replace(range, mark);
    return FilteredQuery(
      definitions,
      field: next.field,
      cursor: next.cursor,
      marks: {...known, mark: filter},
    );
  }

  /// This with every filter as [change] makes it, all in their own place.
  FilteredQuery changingFilters(SearchFilter Function(SearchFilter) change) =>
      FilteredQuery(
        definitions,
        field: field,
        cursor: cursor,
        marks: {
          for (final MapEntry(:key, :value) in marks.entries)
            key: change(value),
        },
      );

  /// This query with the cursor at [cursor]. When that leaves the [draft], its
  /// value is [left], if it has one by then.
  FilteredQuery at(int cursor, {SearchFilterValue? left}) {
    final moved = _with(field, cursor);
    return left == null || draft == null || moved.draft != null
        ? moved
        : moved._put(_open!.range, SearchFilter(draft!.definition, left));
  }

  /// This query with room for more behind a filter at its end.
  FilteredQuery goingOn() =>
      field.isNotEmpty && marks.containsKey(field[field.length - 1])
      ? _with("$field ", field.length + 1)
      : this;

  /// This query without the character at [at].
  FilteredQuery erased(int at) =>
      _replace(TextRange(start: at, end: at + 1), "");

  /// Asks for the value of [definition] where the cursor is.
  FilteredQuery start(KeyValueSelectorDefinition definition) {
    final range = _open?.range ?? TextRange.collapsed(cursor);
    final before = range.start == 0 ? " " : field[range.start - 1];
    final name = _beforeFilter.contains(before)
        ? definition.key
        : " ${definition.key}";
    final after = field.substring(range.end);
    final apart = after.isEmpty || _nextToFilter.contains(after[0]) ? "" : " ";
    return _with(
      "${field.substring(0, range.start)}$name$apart$after",
      range.start + name.length,
    );
  }

  /// The first filter whose name the word before the cursor begins, and that
  /// the query does not ask for already.
  ({KeyValueSelectorDefinition definition, String missing})? get completion {
    final begun = _begunName;
    if (draft != null || begun == null) return null;
    final typed = field.substring(begun.start, begun.end).toLowerCase();
    final joined = reading.pieces.any((piece) => piece.filter == null);
    for (final definition
        in definitions.whereType<KeyValueSelectorDefinition>()) {
      if (!joined && uses(definition)) continue;
      for (final name in {definition.key, definition.label}) {
        if (name == definition.key && definition.word.isEmpty) continue;
        if (!name.toLowerCase().startsWith(typed)) continue;
        return (definition: definition, missing: name.substring(typed.length));
      }
    }
    return null;
  }

  /// The letters before the cursor, without an operator in front of them.
  TextRange? get _begunName {
    if (cursor < field.length) return null;
    var start = cursor;
    while (start > 0 &&
        !_endsValue(field[start - 1]) &&
        field[start - 1].trim().isNotEmpty) {
      start--;
    }
    while (start < cursor && "!-".contains(field[start])) {
      start++;
    }
    return start == cursor ? null : TextRange(start: start, end: cursor);
  }

  /// Starts [definition] in the place of the letters that began its name.
  FilteredQuery startNamed(KeyValueSelectorDefinition definition) =>
      _replace(_begunName!, "").start(definition);

  /// Finishes the [draft] with [value], and goes on typing before [rest].
  ///
  /// It takes the place of a filter that can be there only once.
  FilteredQuery complete(SearchFilterValue value, {String rest = ""}) {
    final range = _open!.range;
    final filter = SearchFilter(draft!.definition, value);
    var next = _put(range, filter);
    final mark = range.start;
    final after = next.field.substring(mark + 1);
    next = next._with(
      next.field.replaceRange(
        mark + 1,
        after.startsWith(" ") ? mark + 2 : mark + 1,
        after.startsWith(")") ? rest : " $rest",
      ),
      mark + 1 + (after.startsWith(")") ? 0 : 1) + rest.length,
    );
    final pieces = next.reading.pieces;
    if (!pieces.any((piece) => piece.start == mark && piece.isAlone)) {
      return next;
    }
    for (final piece in pieces.reversed) {
      final other = next.marks[next.field[piece.start]];
      if (!piece.isAlone || piece.start == mark || other == null) continue;
      if (_replaces(filter.definition, other) || other._sameAs(filter)) {
        next = next.withoutFilter(piece.start);
      }
    }
    return next;
  }

  /// Takes the unfinished filter out, with what turns it around.
  FilteredQuery withoutDraft() => switch (_open) {
    null => this,
    (draft: _, :final range) => _replace(
      TextRange(
        start: _notBefore(range.start)?.start ?? range.start,
        end: range.end,
      ),
      "",
    ),
  };

  /// The operator right before [at] that turns around what stands there.
  QueryPiece? _notBefore(int at) => reading.pieces.lastWhereOrNull(
    (piece) =>
        piece.filter == null &&
        piece.end <= at &&
        field.substring(piece.end, at).trim().isEmpty &&
        _isNot(piece),
  );

  bool _isNot(QueryPiece piece) => const {
    "!",
    "-",
    "not",
  }.contains(field.substring(piece.start, piece.end).toLowerCase());

  /// Takes out the filter at [at], with the operators and the brackets that
  /// have nothing left to do.
  FilteredQuery withoutFilter(int at) {
    final pieces = reading.pieces;
    var first = pieces.indexWhere((piece) => piece.start == at);
    var last = first;
    String? sign(int index) => switch (pieces.elementAtOrNull(index)) {
      final piece? when index >= 0 && piece.filter == null =>
        field.substring(piece.start, piece.end).toLowerCase(),
      _ => null,
    };
    while (true) {
      if (first > 0 && sign(first - 1) != null && _isNot(pieces[first - 1])) {
        first--;
      } else if (first > 0 && sign(first - 1) == "(" && sign(last + 1) == ")") {
        first--;
        last++;
      } else {
        break;
      }
    }
    if (first > 0 && _joins(sign(first - 1))) {
      first--;
    } else if (_joins(sign(last + 1))) {
      last++;
    }
    final start = pieces[first].start;
    var end = pieces[last].end;
    final apart = start == 0 || field[start - 1] == " ";
    if (apart && end < field.length && field[end] == " ") end++;
    return _replace(TextRange(start: start, end: end), "");
  }

  static bool _joins(String? sign) =>
      const {"&", "&&", "and", "|", "||", "or"}.contains(sign);

  /// Leaves out what the filter at [at] finds, or stops leaving it out.
  FilteredQuery turned(int at) => switch (_notBefore(at)) {
    final before? => _replace(TextRange(start: before.start, end: at), ""),
    null => _replace(
      TextRange.collapsed(at),
      at == 0 || _beforeFilter.contains(field[at - 1]) ? "not " : " not ",
    ),
  };

  /// The words in every place.
  FilteredQuery everywhere() =>
      _with(reading.context.normalizedQuery, field.length);
}

/// The characters a finished filter can be: those Unicode leaves to programs.
const _firstMark = 0xE000;
const _markCount = 6400;

/// What a filter can stand right behind.
const _beforeFilter = " (!-&|";

/// What can stand right behind a filter.
const _nextToFilter = " )&|";

bool _replaces(KeyValueSelectorDefinition? definition, SearchFilter filter) =>
    definition != null &&
    definition.multiplicity == QueryMultiplicity.single &&
    filter.definition.id == definition.id;

String _quoted(String value) {
  if (!value.contains(RegExp(r"""[\s'"|&()]"""))) return value;
  final quote = value.contains('"') ? "'" : '"';
  return "$quote$value$quote";
}
