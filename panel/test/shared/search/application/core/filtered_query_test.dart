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
const _definitions = [_book, _type, _tag];

void main() {
  FilteredQuery parse(String text) => FilteredQuery.parse(text, _definitions);
  FilteredQuery complete(FilteredQuery query, String value) =>
      query.complete(SearchFilterValue(value));

  test("written filters become filters in the place they have", () {
    const text = 'old book:"Main story" map !type:Page road';
    final query = parse(text);

    expect(_shown(query), ["book:Main story", "type:Page"]);
    expect(query.text, text);
    expect(query.written(query.field), text);
    expect(query.field.length, "old * map !* road".length);
  });

  test("a query survives being copied and pasted, whole and in part", () {
    for (final text in [
      "!(type:Page | book:Main) & lamp",
      'not book:"The old road" or (#a and #b)',
      "do not enter -type:Cue",
    ]) {
      final query = parse(text);
      final pasted = parse(query.written(query.field));
      expect(query.written(query.field), text);
      expect(pasted.reading.context, query.reading.context);
    }
    final query = parse("lamp type:Page");
    final beside = query.typed("${query.field}road").field;
    expect(query.written(beside), "lamp type:Page road");
    expect(query.written(beside.substring(5)), "type:Page road");
  });

  test("a typed filter name asks for its value, like a picked one", () {
    final typed = parse("village ").typed("village type:");
    final picked = parse("village ").start(_type);

    for (final query in [typed, picked, parse("village").start(_type)]) {
      expect(query.field, "village type:");
      expect(query.draft, const SearchFilterDraft(_type));
      expect(query.text, "village ", reason: "unfinished, so not asked for");
    }
  });

  test("a filter is finished where the cursor is, whatever is around it", () {
    for (final (before, after, text) in [
      ("!", "", "!type:Page "),
      ("NOT ", " lamp", "NOT type:Page lamp"),
      ("!(#a | ", ")", "!(#a | type:Page)"),
      ("lamp ", " #a", "lamp type:Page #a"),
    ]) {
      final around = parse("$before$after");
      final at = around.field.length - parse(after).field.length;
      final query = complete(around.at(at).start(_type), "Page");
      expect(query.text, text);
      expect(query.draft, isNull);
    }
  });

  test("what is typed around a filter stays around it", () {
    var query = parse("type:Page");
    final mark = query.field;
    query = query.typed("!$mark", cursor: 1);
    expect(query.text, "!type:Page");
    query = query.typed("!($mark", cursor: 2);
    query = query.typed("!($mark | #").typed("!($mark | #a");
    expect(query.draft?.typed, "a");
    query = query.typed("!($mark | #a )").at(8, left: null);
    expect(query.field, "!($mark | #a )");
  });

  test("a filter that counts once takes the place of the earlier one", () {
    final query = complete(parse("type:Page book:Main ").start(_type), "Cue");
    expect(_shown(query), ["book:Main", "type:Cue"]);
    expect(_shown(complete(parse("#quest #old ").start(_tag), "Quest")), [
      "#old",
      "#Quest",
    ]);
    for (final text in ["type:Page | ", "!type:Page "]) {
      expect(_shown(complete(parse(text).start(_type), "Cue")), [
        "type:Page",
        "type:Cue",
      ], reason: "both count in $text");
    }
  });

  test("a filter turns around and back", () {
    final query = parse("lamp type:Page #a");
    final turned = query.turned(5);
    expect(turned.text, "lamp not type:Page #a");
    expect(turned.reading.pieces[1].isNegated, isTrue);
    expect(turned.turned(9).text, query.text);
    expect(parse("!type:Page").turned(1).text, "type:Page");
  });

  test("a filter that is taken out leaves no operator or bracket behind", () {
    for (final (text, at, left) in [
      ("lamp !type:Page road", 6, "lamp road"),
      ("#a | type:Page", 4, "#a "),
      ("type:Page | #a", 0, "#a"),
      ("lamp !(type:Page) & #a", 7, "lamp #a"),
      ("(#a | type:Page) lamp", 5, "(#a ) lamp"),
    ]) {
      expect(parse(text).withoutFilter(at).text, left, reason: text);
    }
  });

  test("an unfinished filter leaves with what turns it around", () {
    expect(parse("lamp ").typed("lamp !type:").withoutDraft().field, "lamp ");
  });

  test("leaving a filter whose value is there finishes it", () {
    final query = parse("").typed("type:").typed("type:page");
    final left = query.at(0, left: const SearchFilterValue("Page"));
    expect(_shown(left), ["type:Page"]);
    expect(query.at(0).reading.missing, "a type");
  });

  test("values with spaces and quotes survive being written", () {
    for (final name in ["Main story", 'The "old" road', "Rock'n"]) {
      final query = complete(parse("").start(_book), name);
      expect(parse(query.text).filters.single.value.text, name);
    }
  });

  group("a filter name is completed", () {
    for (final (words, filter, missing) in [
      ("b", _book, "ook:"),
      ("old Ty", _type, "pe:"),
      ("type", _type, ":"),
      ("!ty", _type, "pe:"),
      ("(b", _book, "ook:"),
      ("type:Page | ty", _type, "pe:"),
    ]) {
      test("from $words", () {
        final completion = parse(words).completion!;
        expect(completion.definition, filter);
        expect(completion.missing, missing);
        expect(
          parse(words).startNamed(filter).draft,
          SearchFilterDraft(filter),
        );
      });
    }

    test("but not after a space, inside another, or when it is used", () {
      for (final text in ["type ", "typed", "book:", "type:Page t"]) {
        expect(parse(text).completion, isNull, reason: text);
      }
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

  test("the values are asked for with the first word and the filters that "
      "count on their own", () {
    final request = parse("type:Page !#a ")
        .start(_book)
        .typed("${parse("type:Page !#a ").field}book:main st")
        .completionRequest!;

    expect(request.selectorId, "book");
    expect(request.partial, "main");
    expect(request.scope!.selectors.single.value, "Page");
    expect(parse("type:Page").completionRequest, isNull);
  });
}

List<String> _shown(FilteredQuery query) => [
  for (final SearchFilter(:definition, :value) in query.filters)
    "${definition.key}${value.text}",
];
