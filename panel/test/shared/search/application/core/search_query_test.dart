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
  SearchQueryReading read(String text) =>
      SearchQueryReading.parse(text, definitions: const [kind, book]);

  test("words may stand before, between and behind filters", () {
    final query = read("old kind:page map in:Main road");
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
  });

  test("alternatives and exclusions follow the shared grammar", () {
    expect(
      _written(read("kind:page OR NOT kind:book ").context.selectorExpression),
      "(kind:page OR NOT kind:book)",
    );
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
