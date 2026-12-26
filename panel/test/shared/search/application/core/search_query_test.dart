import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const kind = KeyValueSelectorDefinition(
    id: "kind",
    key: "kind:",
    value: QuerySelectorValue.sourceBacked(),
  );
  const book = KeyValueSelectorDefinition(
    id: "book",
    key: "in:",
    value: QuerySelectorValue.sourceBacked(),
  );
  const type = KeyValueSelectorDefinition(
    id: "type",
    key: "type:",
    value: QuerySelectorValue.sourceBacked(),
  );

  /// Reads [text], whose `|` stands for the cursor.
  SearchQueryReading read(String text) =>
      _at(text).readQuery(const [kind, book, type]);

  test("words may stand before, between and behind filters", () {
    final query = read("old kind:page map in:Main road|");
    expect(query.context.normalizedQuery, "old map road");
    expect(query.context.terms, ["old", "map", "road"]);
    expect(query.context.selectors.map((selector) => selector.value), [
      "page",
      "Main",
    ]);
    expect(
      _written(query.context.selectorExpression),
      "(kind:page AND in:Main)",
    );
    expect(query.used, {"kind", "book"});
    expect(query.open, isNull);
  });

  test("the filter at the cursor is open, and the others scope it", () {
    final query = read('kind:entry map type:"Quest o|');
    expect(query.open!.definition, type);
    expect(query.open!.partial, "Quest o");
    expect(query.open!.closed, isFalse);
    expect(_written(query.open!.scope), "kind:entry");
    expect(query.used, {"kind"});
  });

  test("an alternative does not scope the open filter", () {
    expect(read("kind:page OR kind:|").open!.scope, isNull);
  });

  test("a filter behind the cursor is not open", () {
    final query = read("kind: map|");
    expect(query.open, isNull);
    expect(query.context.normalizedQuery, "map");
  });

  test("a value the cursor stands behind is closed by a space", () {
    expect(read("kind:page| map").open!.closed, isTrue);
    expect(read("kind:page|").open!.closed, isFalse);
  });

  test("alternatives and exclusions follow the shared grammar", () {
    expect(
      _written(read("kind:page OR NOT kind:book |").context.selectorExpression),
      "(kind:page OR NOT kind:book)",
    );
  });

  test("a filter starts behind the query or replaces the open one", () {
    expect(_at("map|").startFilter(kind), _at("map kind:|"));
    expect(
      _at("in:Ma| map").startFilter(kind, open: read("in:Ma| map").open),
      _at("kind:| map"),
    );
  });

  for (final (before, value, after) in [
    ("type:di|", "Dialogue", "type:Dialogue |"),
    ('type:"quest|', "Quest reward", 'type:"Quest reward" |'),
    ("in:co| map", "Coastal Tales", 'in:"Coastal Tales" |map'),
    ("in:|", 'The "old" road', "in:'The \"old\" road' |"),
  ]) {
    test("$value completes $before", () {
      expect(_at(before).completeFilter(read(before).open!, value), _at(after));
    });
  }

  test("dropping a filter keeps the rest of the query", () {
    TextEditingValue drop(String text) =>
        _at(text).dropFilter(read(text).open!);
    expect(drop("kind:|"), _at("|"));
    expect(drop("kind:page in:x|"), _at("kind:page |"));
    expect(drop("old in:x| map"), _at("old |map"));
  });
}

TextEditingValue _at(String text) => TextEditingValue(
  text: text.replaceFirst("|", ""),
  selection: TextSelection.collapsed(offset: text.indexOf("|")),
);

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
