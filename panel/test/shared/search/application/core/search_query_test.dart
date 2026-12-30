import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const definitions = [
    KeyValueSelectorDefinition(id: "tag", key: "tag:"),
    KeyValueSelectorDefinition(id: "book", key: "book:"),
    KeyValueSelectorDefinition(id: "hash", key: "#", name: "Mark"),
    KeyValueSelectorDefinition(id: "exact", key: "exact:", caseSensitive: true),
  ];
  SearchQueryReading read(String text, {int? cursor}) =>
      SearchQueryReading.parse(text, definitions: definitions, cursor: cursor);

  /// What [reading] asks for: its filters, then its words.
  String asked(SearchQueryReading reading) => [
    ?_written(reading.context.selectorExpression),
    if (reading.context.normalizedQuery case final words when words.isNotEmpty)
      "'$words'",
  ].join(" ");

  group("reads", () {
    for (final (text, expected) in [
      ("old tag:a map book:Main road", "(tag:a AND book:Main) 'old map road'"),
      ("NOT tag:a", "NOT tag:a"),
      ("not tag:a", "NOT tag:a"),
      ("!tag:a", "NOT tag:a"),
      ("! tag:a", "NOT tag:a"),
      ("-tag:a", "NOT tag:a"),
      ("!!tag:a", "NOT NOT tag:a"),
      ("lamp !tag:a", "NOT tag:a 'lamp'"),
      ("!(tag:a | book:X) & lamp", "NOT (tag:a OR book:X) 'lamp'"),
      ("lamp and not (tag:a or book:X)", "NOT (tag:a OR book:X) 'lamp'"),
      ("tag:a OR tag:b AND tag:c", "(tag:a OR (tag:b AND tag:c))"),
      ("tag:a tag:b || tag:c", "(tag:a AND (tag:b OR tag:c))"),
      ("(tag:a | tag:b) && -book:X", "((tag:a OR tag:b) AND NOT book:X)"),
      ("tag:a&tag:b|#c", "((tag:a AND tag:b) OR #c)"),
      ('tag:"Side quest" lamp', "tag:Side quest 'lamp'"),
      ("tag:'Side quest'", "tag:Side quest"),
      ("TAG:a exact:b EXACT:c", "(tag:a AND exact:b) 'EXACT:c'"),
      ("(lamp tag:a)", "tag:a 'lamp'"),
      ("tag:a)", "tag:a"),
    ]) {
      test(text, () => expect(asked(read(text)), expected));
    }
  });

  group("leaves words as they are", () {
    for (final (text, words) in [
      ("do not enter", "do not enter"),
      ("salt and pepper or sugar", "salt and pepper or sugar"),
      ("rock & roll", "rock & roll"),
      ("lamp (old)", "lamp (old)"),
      ("old - new well-known", "old - new well-known"),
      ("cannot subtag:a", "cannot subtag:a"),
      ('"do not" enter', "do not enter"),
      ('"tag:a or not"', "tag:a or not"),
    ]) {
      test(text, () {
        final reading = read("$text ", cursor: 0);
        expect(asked(reading), "'$words'");
        expect(reading.remark, isNull);
      });
    }

    test("and beside a filter too", () {
      expect(asked(read("do not enter tag:a")), "tag:a 'do not enter'");
    });
  });

  group("keeps searching for what came before an unfinished part", () {
    for (final (text, expected, missing) in [
      ("lamp !", "'lamp'", "a filter to leave out"),
      ("do not", "'do'", "a filter to leave out"),
      ("do not ", "'do'", "a filter to leave out"),
      ("lamp -", "'lamp'", "a filter to leave out"),
      ("lamp !ta", "'lamp'", "a filter to leave out"),
      ("lamp !tag:", "'lamp'", "a tag"),
      ('lamp tag:"', "'lamp'", "a tag"),
      ("tag:a &", "tag:a", "another filter or a word"),
      ("tag:a and ", "tag:a", "another filter or a word"),
      ("tag:a | ", "tag:a", "another filter"),
      ("tag:a | !tag:", "tag:a", "a tag"),
      ("lamp (", "'lamp'", "filters, then )"),
      ("lamp !(tag:a", "'lamp'", ") to close the group"),
      ("lamp !(tag:a | ", "'lamp'", "another filter"),
      ("book:X | (tag:a | (tag:b ", "book:X", ") to close the group"),
    ]) {
      test(text, () {
        final reading = read(text);
        expect(asked(reading), expected);
        expect(reading.missing, missing);
      });
    }

    test("and for what stands behind the cursor", () {
      for (final (before, after) in [
        ("!", " lamp"),
        ("NOT", " lamp"),
        ("!(tag:a", " lamp"),
        ("!(tag:a |", " lamp"),
      ]) {
        final reading = read("$before$after", cursor: before.length);
        expect(asked(reading), "'lamp'", reason: before);
        expect(reading.missing, isNotNull, reason: before);
      }
    });

    test("but not when the filter is there already", () {
      final reading = read("!tag:a", cursor: 1);
      expect(asked(reading), "NOT tag:a");
      expect(reading.missing, isNull);
    });
  });

  test("tells what a search cannot do with words", () {
    for (final (text, remark) in [
      ("tag:a | lamp", "“or” joins filters only"),
      ("-lamp", "only filters can be left out"),
      ("!(tag:a lamp)", "only filters can be left out"),
    ]) {
      expect(read(text).remark, remark, reason: text);
      expect(asked(read(text)), contains("lamp"));
    }
  });

  test("tells which filters are asked for on their own and which are left "
      "out", () {
    final pieces = [
      for (final piece in read(
        "tag:a lamp !tag:b & book:X (tag:c | -tag:d)",
      ).pieces)
        if (piece.filter case QueryFilterText(:final value))
          (value, piece.isAlone, piece.isNegated),
    ];
    expect(pieces, [
      ("a", true, false),
      ("b", false, true),
      ("X", true, false),
      ("c", false, false),
      ("d", false, true),
    ]);
  });
}

/// [expression] in the query language, with every pair in parentheses.
String? _written(SearchSelectorExpression? expression) => switch (expression) {
  null => null,
  SearchSelectorLeafExpression(:final selector) =>
    "${selector.key}${selector.value}",
  SearchSelectorBinaryExpression(:final operator, :final left, :final right) =>
    "(${_written(left)} ${operator.name.toUpperCase()} ${_written(right)})",
  SearchSelectorNotExpression(:final expression) =>
    "NOT ${_written(expression)}",
};
