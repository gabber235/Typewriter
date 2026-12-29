import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _type = KeyValueSelectorDefinition(
  id: "type",
  key: "type:",
  multiplicity: QueryMultiplicity.single,
  value: QuerySelectorValue.sourceBacked(),
);
const _book = KeyValueSelectorDefinition(
  id: "book",
  key: "book:",
  multiplicity: QueryMultiplicity.single,
  value: QuerySelectorValue.sourceBacked(),
);
const _tag = KeyValueSelectorDefinition(id: "tag", key: "#");
const _definitions = [_book, _type, _tag, onlyNewSelector];

void main() {
  FilteredQuery parse(String text) => FilteredQuery.parse(text, _definitions);

  test("written filters become filters, and the rest stays words", () {
    final query = parse('old book:"Main story" map type:Page road');

    expect(_shown(query), ["book:Main story", "type:Page"]);
    expect(query.words, "old map road ");
    expect(query.text, 'book:"Main story" type:Page old map road');
  });

  test("a typed filter name asks for its value, like a picked one", () {
    final typed = const FilteredQuery(words: "village")
        .typed("village type:", _definitions);

    expect(typed, const FilteredQuery(words: "village ").start(_type));
    expect(typed.field, "");
    expect(typed.text, "village ", reason: "unfinished, so not searched for");
  });

  test("a filter with one value is on or off and never asks for it", () {
    final on = const FilteredQuery(words: "old ").toggle(onlyNewSelector);
    expect(on.draft, isNull);
    expect(on.text, "only:new old");
    expect(on.toggle(onlyNewSelector), const FilteredQuery(words: "old "));
    expect(parse("old only:"), on, reason: "typed, it is on as well");
  });

  test("a finished filter gives the words back, ready to go on", () {
    final query = parse("village type:")
        .typed("sequence p", _definitions)
        .complete(const SearchFilterValue("Sequence page", kind: "Page type"));

    expect(_shown(query), ["type:Sequence page"]);
    expect(query.filters.single.value.kind, "Page type");
    expect(query.field, "village ");
    expect(query.text, 'type:"Sequence page" village');
  });

  test("a filter that counts once takes the place of the earlier one", () {
    final choosing = parse("type:Page book:Main").start(_type);
    expect(_shown(choosing), ["type:Page", "book:Main"]);
    expect(choosing.kept.single.definition, _book);
    expect(choosing.withoutDraft(), parse("type:Page book:Main"));

    final query = choosing.complete(const SearchFilterValue("Cue"));
    expect(_shown(query), ["type:Cue", "book:Main"]);
    expect(_shown(parse("#quest #old #Quest")), ["#Quest", "#old"]);
  });

  test("filters joined by more than and stay as they were written", () {
    for (final text in ["type:Page OR type:Cue", "NOT type:Page"]) {
      expect(parse(text).filters, isEmpty);
      expect(parse(text).text, text);
    }
  });

  test("values with spaces and quotes survive being written", () {
    for (final name in ["Main story", 'The "old" road', "Rock'n"]) {
      final query = parse("book:").complete(SearchFilterValue(name));
      expect(parse(query.text).filters.single.value.text, name);
    }
  });

  group("a filter name is completed", () {
    for (final (words, filter, missing) in [
      ("b", _book, "ook:"),
      ("old Ty", _type, "pe:"),
      ("type", _type, ":"),
    ]) {
      test("from $words", () {
        final completion = FilteredQuery(words: words)
            .completion(_definitions)!;
        expect(completion.definition, filter);
        expect(completion.missing, missing);
      });
    }

    test("but not after a space, inside another, or when it is used", () {
      expect(parse("type ").completion(_definitions), isNull);
      expect(parse("typed").completion(_definitions), isNull);
      expect(parse("book:").completion(_definitions), isNull);
      expect(parse("type:Page t").completion(_definitions), isNull);
    });

    test("in the place of the word that began it", () {
      expect(
        parse("old ty").startNamed(_type),
        const FilteredQuery(words: "old ").start(_type),
      );
    });
  });

  group("what is typed of a value", () {
    const values = [
      SearchFilterValue("Page"),
      SearchFilterValue("Page element"),
      SearchFilterValue("Main story"),
    ];
    (String, String)? settle(String typed, {bool any = false}) {
      final settled = SearchFilterDraft(
        _type,
        typed: typed,
      ).settle(any ? null : values);
      return settled == null ? null : (settled.value.text, settled.rest);
    }

    test("is finished by a space when no value goes on with it", () {
      expect(settle("page"), isNull);
      expect(settle("page "), isNull, reason: "Page element goes on");
      expect(settle("page village"), ("Page", "village"));
      expect(settle("main story "), ("Main story", ""));
      expect(settle("main road"), isNull);
    });

    test("is finished by its closing quote", () {
      expect(settle('"page'), isNull);
      expect(settle('"page"'), ("Page", ""));
      expect(settle('"unknown"'), isNull);
    });

    test("is any word when the filter takes any text", () {
      expect(settle("quest", any: true), isNull);
      expect(settle("quest old road", any: true), ("quest", "old road"));
      expect(settle('"two words" old', any: true), ("two words", "old"));
    });
  });

  test(
    "the values are asked for with the first word and the other filters",
    () {
      final request = parse("type:Page book:")
          .typed("main st", _definitions)
          .completionRequest!;

      expect(request.selectorId, "book");
      expect(request.partial, "main");
      expect(request.scope!.selectors.single.value, "Page");
      expect(parse("type:Page").completionRequest, isNull);
    },
  );
}

List<String> _shown(FilteredQuery query) => [
  for (final SearchFilter(:definition, :value) in query.filters)
    "${definition.key}${value.text}",
];
