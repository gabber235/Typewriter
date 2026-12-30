import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Each inked piece of [source] with its ink, brackets and signs left out.
List<String> _inks(
  String source, {
  FormulaGrammar grammar = FormulaGrammar.expression,
}) => [
  for (final span in FormulaReading.of(source, grammar: grammar).inks)
    if (span.ink != FormulaInk.bracket && span.ink != FormulaInk.operator)
      "${source.substring(span.start, span.end)} ${span.ink.name}",
];

void main() {
  test("every piece of a formula has the ink of what it is", () {
    expect(_inks("let gain = quest.reward(level = 2) // why\nMoney(gain)"), [
      "let keyword",
      "gain local",
      "quest name",
      "reward function",
      "level argument",
      "2 number",
      "// why comment",
      "Money type",
      "gain local",
    ]);
    expect(_inks(r'"Hi\n ${name:#}, $n" is String'), [
      '"Hi text',
      r"\n escape",
      "  text",
      r"${ hole",
      "name name",
      ":# format",
      "} hole",
      ",  text",
      r"$ hole",
      "n name",
      '" text',
      "is keyword",
      "String type",
    ]);
    expect(_inks("members.filter(.is_veteran).map { it.coins }"), [
      "members name",
      "filter function",
      "is_veteran member",
      "map function",
      "it local",
      "coins member",
    ]);
    expect(_inks("Map<Ref<Npc>, Mood>", grammar: FormulaGrammar.type), [
      "Map type",
      "Ref type",
      "Npc type",
      "Mood type",
    ]);
  });

  test("the inks of any text lie in order and never on each other", () {
    for (final source in [
      r'"a ${"b ${c:#} d"} e" /* x */ + `Dragon Quest`',
      r'"open ${ name',
      "when (x) { is A(b) if b > 1 -> b\n else ->",
      r'"\q\u0041',
    ]) {
      var from = 0;
      for (final span in FormulaReading.of(source).inks) {
        expect(span.start, greaterThanOrEqualTo(from), reason: source);
        from = span.end;
      }
      expect(from, lessThanOrEqualTo(source.length));
    }
  });

  test("a name means the same only where it is introduced once", () {
    const source = "let a = a\nlet b = { a -> a + 1 }\na";
    final reading = FormulaReading.of(source);
    List<int> same(int at) => [for (final it in reading.sameAs(at)) it.start];
    expect(same(4), [4, source.length - 1]);
    expect(same(8), [8]);
    expect(same(source.indexOf("a ->")), [
      source.indexOf("a ->"),
      source.indexOf("a + 1"),
    ]);
  });

  test("a caret beside a bracket finds the pair, in a text's value too", () {
    const source = r'f((a), "${b}")';
    final reading = FormulaReading.of(source);
    (int, int)? pair(int at) => switch (reading.pairAt(at)) {
      FormulaPair(:final open, :final close) => (open.start, close.start),
      null => null,
    };
    expect(pair(2), (1, 13));
    expect(pair(3), (2, 4));
    expect(pair(5), (2, 4));
    expect(pair(10), (8, 11));
    expect(pair(4), (2, 4));
    expect(pair(7), isNull);
  });

  test("a caret among arguments knows its call and which one it is at", () {
    (String, int, String?)? call(String marked) {
      final at = marked.indexOf("|");
      final source = marked.replaceFirst("|", "");
      final place = FormulaReading.of(source).callAt(at);
      return place == null
          ? null
          : (place.callee.textInside(source), place.argument, place.named);
    }

    expect(call("round(|)"), ("round", 0, null));
    expect(call("round(a, |"), ("round", 1, null));
    expect(call("round(max(1, 2), |)"), ("round", 1, null));
    expect(call("round(max(1, |2), 3)"), ("max", 1, null));
    expect(call("give(sword, amount = |)"), ("give", 1, "amount"));
    expect(call("round((a|))"), isNull);
    expect(call("round(a)|"), isNull);
    expect(call(r'f("${g(1, |)}")'), ("g", 1, null));
    expect(call('f("a, |")'), isNull);
  });

  group("advice", () {
    List<FormulaAdvice> advice(
      String source, {
      List<skir.FormulaTextProblem> realm = const [],
    }) => FormulaAdvice.of(FormulaReading.of(source), realm: realm);
    String fixed(String source, FormulaAdvice advice) => source.replaceRange(
      advice.fix!.at.start,
      advice.fix!.at.end,
      advice.fix!.insert,
    );

    test("says what is missing and puts it there", () {
      for (final (source, after) in [
        ("round(a", "round(a)"),
        ("[a, b ", "[a, b] "),
        ('"abc', '"abc"'),
        ("a ? b", "a ? b : "),
        ("max(1, 2 // note", "max(1, 2) // note"),
        ("max(1, 2 /* a */ // b ", "max(1, 2) /* a */ // b "),
        ("a ? b // note", "a ? b :  // note"),
        ("if a > 1 { b } else { c }", "if (a > 1) { b } else { c }"),
      ]) {
        final only = advice(source).single;
        expect(
          only.message,
          contains(RegExp("missing|no closing|comes|brackets")),
        );
        expect(fixed(source, only), after);
      }
    });

    test("an empty formula has nothing wrong with it", () {
      expect(advice("  "), isEmpty);
    });

    test(
      "the Realm's words for the syntax are left out, and its others stay",
      () {
        final span = skir.FormulaTextSpan(start: 0, end: 1);
        final found = advice(
          "a.b +",
          realm: [
            for (final code in ["formula_syntax", "formula_nullable_read"])
              skir.FormulaTextProblem(
                span: span,
                code: code,
                message: code,
                needsInput: false,
              ),
          ],
        );
        expect(found.map((it) => it.code), ["formula_nullable_read", null]);
        expect(fixed("a.b +", found.first), "a?.b +");
      },
    );

    test("waits while a person still writes at that place", () {
      final reading = FormulaReading.of("round(a, ");
      final only = advice("round(a, ").single;
      expect(only.isBeingWritten(reading, 9), isTrue);
      expect(only.isBeingWritten(reading, 2), isFalse);
    });

    test("finds the name a person meant", () {
      const names = ["base_reward", "base_bonus", "level"];
      expect(FormulaAdvice.meant("base_rewrad", names), "base_reward");
      expect(FormulaAdvice.meant("levl", names), "level");
      expect(FormulaAdvice.meant("dragon", names), isNull);
    });
  });
}
