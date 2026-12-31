import "package:typewriter_panel/typewriter_panel.dart";

/// One query text as a search and its field understand it.
///
/// Filters are joined by `&`, `|`, "and", "or" and nothing at all, turned
/// around by `!`, `-` and "not", and grouped by brackets. From tight to loose:
/// not, and, or, and standing next to each other.
///
/// An operator only counts beside a filter, so "do not enter" and "rock & roll"
/// are words. Between double quotes everything is a word.
///
/// What is unfinished around the cursor is left out, so the search stays what
/// it was before it, and [missing] says what it waits for.
final class SearchQueryReading {
  const SearchQueryReading._({
    required this.context,
    required this.pieces,
    required this.unfinished,
    required this.missing,
    required this.remark,
  });

  /// Reads [text] with [definitions].
  ///
  /// The text of a field has [marks]: characters that each stand for a finished
  /// filter. A filter that is written out there still needs its value, and the
  /// one at the start of [open] takes all of it.
  factory SearchQueryReading.parse(
    String text, {
    required List<QuerySelectorDefinition> definitions,
    Map<String, SearchFilter>? marks,
    TextRange open = TextRange.empty,
    int? cursor,
  }) {
    final names = [...definitions.whereType<KeyValueSelectorDefinition>()];
    final all = _Scanner(text, names, marks, open).scan();
    final unfinished = _Unfinished(all, names, cursor ?? text.length)..find();
    final kept = [
      for (final token in all)
        if (!unfinished.leftOut.contains(token)) token,
    ];
    _tellOperatorsFromWords(kept);
    final reader = _Reader(kept);
    final read = reader.read();
    final normalizedQuery = read.words
        .join(" ")
        .trim()
        .replaceAll(RegExp(r"\s+"), " ");
    return SearchQueryReading._(
      context: SearchQueryContext(
        normalizedQuery: normalizedQuery,
        terms: _searchTerms(normalizedQuery),
        selectors: read.expression?.selectors ?? const [],
        selectorExpression: read.expression,
      ),
      pieces: [
        for (final token in all)
          if (token.kind != _Kind.word)
            QueryPiece(
              start: token.start,
              end: token.end,
              filter: token.filter,
              isNegated: token.negated,
              isAlone: token.alone,
            ),
      ],
      unfinished: [
        for (final token in all)
          if (unfinished.leftOut.contains(token))
            TextRange(start: token.start, end: token.end),
      ],
      missing: unfinished.missing,
      remark: reader.remark,
    );
  }

  /// What a source is asked for.
  final SearchQueryContext context;

  /// The filters, operators and brackets in the order of the text.
  final List<QueryPiece> pieces;

  /// The parts that the search leaves out for now, in the order of the text.
  final List<TextRange> unfinished;

  /// What an unfinished part waits for, null when the query is whole.
  final String? missing;

  /// What the query asks for that a search cannot do.
  final String? remark;
}

/// A part of a query that is no word.
@immutable
final class QueryPiece {
  const QueryPiece({
    required this.start,
    required this.end,
    required this.filter,
    required this.isNegated,
    required this.isAlone,
  });

  final int start;
  final int end;

  /// The filter written here, null for an operator or a bracket.
  final QueryFilterText? filter;

  /// Whether an operator right before it turns it around.
  final bool isNegated;

  /// Whether the query asks for it on its own, outside a group and without
  /// "or" and "not".
  final bool isAlone;
}

/// A filter as it is written, with its value as far as that is there.
@immutable
final class QueryFilterText {
  const QueryFilterText(this.definition, this.value);

  final KeyValueSelectorDefinition definition;
  final String? value;

  SearchParsedSelector get selector => SearchParsedSelector(
    selectorId: definition.id,
    key: definition.key,
    value: value,
  );
}

enum _Kind { open, close, and, or, not, filter, word }

final class _Token {
  _Token(this.kind, this.start, this.end, this.text, {this.filter});

  _Kind kind;
  final int start;
  final int end;
  final String text;
  final QueryFilterText? filter;

  bool negated = false;
  bool alone = false;

  bool get joins => kind == _Kind.and || kind == _Kind.or;

  /// Whether a filter or a group can begin with it.
  bool get begins =>
      kind == _Kind.filter || kind == _Kind.open || kind == _Kind.not;
}

const _words = {"and": _Kind.and, "or": _Kind.or, "not": _Kind.not};
final _space = RegExp(r"\s");
final _endsWord = RegExp(r"[\s()&|]");
final _endsValue = RegExp(r"""[\s'"()&|]""");

final class _Scanner {
  _Scanner(
    this.text,
    List<KeyValueSelectorDefinition> names,
    this.marks,
    this.open,
  ) : names = names.sortedBy<num>((name) => -name.key.length);

  final String text;
  final List<KeyValueSelectorDefinition> names;
  final Map<String, SearchFilter>? marks;
  final TextRange open;

  List<_Token> scan() {
    final tokens = <_Token>[];
    var at = 0;
    while (at < text.length) {
      if (_space.hasMatch(text[at])) {
        at++;
        continue;
      }
      final token = _next(at);
      tokens.add(token);
      at = token.end;
    }
    return tokens;
  }

  _Token _next(int at) {
    _Token of(_Kind kind, int length) =>
        _Token(kind, at, at + length, text.substring(at, at + length));
    final char = text[at];
    if (marks?[char] case final filter?) {
      return _Token(
        _Kind.filter,
        at,
        at + 1,
        char,
        filter: QueryFilterText(filter.definition, filter.value.text),
      );
    }
    switch (char) {
      case "(":
        return of(_Kind.open, 1);
      case ")":
        return of(_Kind.close, 1);
      case "&":
        return of(_Kind.and, text.startsWith("&&", at) ? 2 : 1);
      case "|":
        return of(_Kind.or, text.startsWith("||", at) ? 2 : 1);
      case "!":
        return of(_Kind.not, 1);
      case "-" when at + 1 == text.length || !_space.hasMatch(text[at + 1]):
        return of(_Kind.not, 1);
      case '"':
        final close = text.indexOf('"', at + 1);
        if (close > 0 && !text.substring(at, close).split("").any(_isMark)) {
          return _Token(
            _Kind.word,
            at,
            close + 1,
            text.substring(at + 1, close),
          );
        }
    }
    for (final name in names) {
      if (_named(name, at)) return _filter(name, at);
    }
    final end = _runEnd(at + 1, _endsWord);
    final word = text.substring(at, end);
    return of(_words[word.toLowerCase()] ?? _Kind.word, end - at);
  }

  bool _isMark(String char) => marks?.containsKey(char) ?? false;

  bool _named(KeyValueSelectorDefinition name, int at) {
    final end = at + name.key.length;
    if (end > text.length) return false;
    final written = text.substring(at, end);
    return name.caseSensitive
        ? written == name.key
        : written.toLowerCase() == name.key.toLowerCase();
  }

  _Token _filter(KeyValueSelectorDefinition name, int at) {
    final from = at + name.key.length;
    final quote = quotes.firstWhereOrNull(
      (quote) => text.startsWith(quote, from),
    );
    var end = _runEnd(from, _endsValue);
    var value = text.substring(from, end);
    if (quote != null) {
      final close = text.indexOf(quote, from + 1);
      end = close < 0 ? text.length : close + 1;
      value = text.substring(from + 1, close < 0 ? end : close);
    }
    if (at == open.start) end = open.end;
    return _Token(
      _Kind.filter,
      at,
      end,
      text.substring(at, end),
      filter: QueryFilterText(
        name,
        value.isEmpty || marks != null ? null : value,
      ),
    );
  }

  int _runEnd(int from, RegExp stop) {
    var end = from;
    while (end < text.length &&
        !stop.hasMatch(text[end]) &&
        !_isMark(text[end])) {
      end++;
    }
    return end;
  }
}

/// Finds what a person is still typing: a filter without its value, an
/// operator with nothing behind it and a group that is still open.
final class _Unfinished {
  _Unfinished(this.tokens, this.names, this.cursor);

  final List<_Token> tokens;
  final List<KeyValueSelectorDefinition> names;
  final int cursor;

  final leftOut = <_Token>{};
  String? missing;

  void find() {
    final before = tokens.indexWhere((token) => token.end > cursor);
    final end = before < 0 ? tokens.length : before;
    _atCursor(end);
    _openGroups(end);
    for (final token in tokens) {
      final filter = token.filter;
      if (filter == null || filter.value != null) continue;
      leftOut.add(token);
      missing ??= "a ${filter.definition.label.toLowerCase()}";
    }
  }

  void _atCursor(int end) {
    final next = tokens.elementAtOrNull(end);
    if (next != null && next.begins) return;
    var from = end;
    final last = from == 0 ? null : tokens[from - 1];
    final value = last?.filter != null && last!.filter!.value == null;
    if (last != null && (value || last.end == cursor && _beginsName(last))) {
      from--;
    }
    final waiting = from == 0 ? null : tokens[from - 1];
    if (waiting == null || !_waits(waiting)) return;
    while (from > 0 && _waits(tokens[from - 1])) {
      from--;
    }
    leftOut.addAll(tokens.getRange(from, end));
    missing = value
        ? null
        : switch (waiting.kind) {
            _Kind.not => "a filter to leave out",
            _Kind.open => "filters, then )",
            _Kind.and => "another filter or a word",
            _ => "another filter",
          };
  }

  bool _waits(_Token token) =>
      token.joins || token.kind == _Kind.not || token.kind == _Kind.open;

  bool _beginsName(_Token token) =>
      token.kind == _Kind.word &&
      names.any(
        (name) =>
            name.word.isNotEmpty &&
            name.key.toLowerCase().startsWith(token.text.toLowerCase()),
      );

  /// Leaves out every group that is still open, up to the cursor. An open
  /// bracket with only words behind it is one itself.
  void _openGroups(int end) {
    final open = <int>[];
    for (var index = 0; index < tokens.length; index++) {
      switch (tokens[index].kind) {
        case _Kind.open:
          open.add(index);
        case _Kind.close:
          if (open.isNotEmpty) open.removeLast();
        case _:
      }
    }
    for (final at in open) {
      if (at >= end) continue;
      final inside = tokens.getRange(at + 1, end);
      if (!inside.any((token) => token.kind == _Kind.filter)) continue;
      var from = at;
      while (from > 0 &&
          (tokens[from - 1].joins || tokens[from - 1].kind == _Kind.not)) {
        from--;
      }
      leftOut.addAll(tokens.getRange(from, end));
      missing ??= ") to close the group";
    }
  }
}

/// Makes every operator and bracket that belongs to no filter a word again, and
/// drops those that close nothing.
void _tellOperatorsFromWords(List<_Token> tokens) {
  final open = <int>[];
  final live = <int>{};
  // A bracket that closes nothing belongs to the filter it stands behind.
  var unopened = 0;
  final stray = <_Token>[];
  for (final (index, token) in tokens.indexed) {
    if (token.kind == _Kind.open) unopened++;
    if (token.kind != _Kind.close) continue;
    if (unopened > 0) {
      unopened--;
    } else if (index > 0 &&
        (tokens[index - 1].kind == _Kind.filter ||
            tokens[index - 1].kind == _Kind.close)) {
      stray.add(token);
    }
  }
  tokens.removeWhere(stray.contains);
  for (final (index, token) in tokens.indexed) {
    if (token.kind == _Kind.open) open.add(index);
    if (token.kind != _Kind.close || open.isEmpty) continue;
    final from = open.removeLast();
    if (tokens
        .getRange(from, index)
        .any((token) => token.kind == _Kind.filter)) {
      live.addAll([from, index]);
    }
  }
  for (var index = tokens.length - 1; index >= 0; index--) {
    final token = tokens[index];
    final next = tokens.elementAtOrNull(index + 1);
    final before = index == 0 ? null : tokens[index - 1];
    final counts = switch (token.kind) {
      _Kind.open || _Kind.close => live.contains(index),
      _Kind.not => next != null && next.begins,
      _Kind.and || _Kind.or =>
        (next != null && next.begins) ||
            before?.kind == _Kind.filter ||
            before?.kind == _Kind.close && live.contains(index - 1),
      _ => true,
    };
    if (!counts) token.kind = _Kind.word;
  }
}

/// What a part of the query asks for.
final class _Read {
  const _Read({this.expression, this.words = const []});

  /// All that [parts] ask for together.
  _Read.all(List<_Read> parts)
    : this(
        expression: parts.fold(
          null,
          (left, part) => _join(left, part.expression, .and),
        ),
        words: [for (final part in parts) ...part.words],
      );

  final SearchSelectorExpression? expression;
  final List<String> words;
}

final class _Reader {
  _Reader(this.tokens);

  final List<_Token> tokens;
  String? remark;
  var _at = 0;

  _Token? get _token => tokens.elementAtOrNull(_at);

  _Read read() => _row(alone: true);

  /// Parts that stand next to each other.
  _Read _row({required bool alone}) {
    final parts = <_Read>[];
    while (_token != null && _token!.kind != _Kind.close) {
      final before = _at;
      if (_or(alone: alone) case final part?) parts.add(part);
      // An operator with nothing on either side.
      if (_at == before) _at++;
    }
    return _Read.all(parts);
  }

  _Read? _or({required bool alone}) {
    final from = _at;
    final parts = <_Read>[];
    do {
      if (_and(alone: alone) case final part?) parts.add(part);
    } while (_takes(_Kind.or));
    if (parts.length < 2) return parts.firstOrNull;
    for (final token in tokens.getRange(from, _at)) {
      token.alone = false;
    }
    if (parts.any((part) => part.words.isNotEmpty)) {
      remark = "“or” joins filters only";
      return _Read.all(parts);
    }
    return _Read(
      expression: parts
          .map((part) => part.expression)
          .reduce((left, right) => _join(left, right, .or)),
    );
  }

  _Read? _and({required bool alone}) {
    final parts = <_Read>[];
    do {
      if (_part(alone: alone) case final part?) parts.add(part);
    } while (_takes(_Kind.and));
    return parts.isEmpty ? null : _Read.all(parts);
  }

  bool _takes(_Kind kind) {
    if (_token?.kind != kind) return false;
    _at++;
    return true;
  }

  _Read? _part({required bool alone}) {
    final token = _token;
    switch (token?.kind) {
      case _Kind.filter:
        _at++;
        token!.alone = alone;
        return _Read(
          expression: SearchSelectorExpression.leaf(token.filter!.selector),
        );
      case _Kind.not:
        _at++;
        final next = _token;
        final part = _part(alone: false);
        if (part == null) return null;
        next!.negated = !next.negated;
        if (part.words.isNotEmpty) remark = "only filters can be left out";
        final expression = part.expression;
        return _Read(
          expression: expression == null
              ? null
              : SearchSelectorExpression.not(expression),
          words: part.words,
        );
      case _Kind.open:
        _at++;
        final group = _row(alone: false);
        _takes(_Kind.close);
        return group;
      case _Kind.word:
        return _Read(words: [_text()]);
      case _:
        return null;
    }
  }

  /// The words from here up to the next filter, operator or bracket.
  String _text() {
    final text = StringBuffer();
    for (var end = _token!.start; _token?.kind == _Kind.word; _at++) {
      final token = _token!;
      if (token.start > end) text.write(" ");
      final next = tokens.elementAtOrNull(_at + 1);
      if ((token.text == "!" || token.text == "-") &&
          next?.start == token.end) {
        remark = "only filters can be left out";
      }
      text.write(token.text);
      end = token.end;
    }
    return text.toString();
  }
}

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
