import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// What a formula says its creator left alone once they edited its text.
void main() {
  skir.DataValue formula(String source, Map<(int, int), String?> names) =>
      namedRecordOf(skir.formulaUse, {
        "source": textValue(source),
        "references": formulaReferences(names),
      });

  /// A display of [text], where each stored place now is at another.
  skir.FormulaDisplay reads(String text, Map<(int, int), (int, int)> names) {
    skir.FormulaTextSpan span((int, int) at) =>
        skir.FormulaTextSpan(start: at.$1, end: at.$2);
    return skir.FormulaDisplay(
      text: text,
      names: [
        for (final MapEntry(key: stored, value: shown) in names.entries)
          skir.FormulaDisplayName(stored: span(stored), shown: span(shown)),
      ],
    );
  }

  final sum = formula("a + b", {(0, 1): "A", (4, 5): "B"});

  test("text that reads as it is stored needs no more than its source", () {
    expect(restatedFormula(sum, "a + b + 1"), isNull);
    expect(restatedFormula(formula("1", const {}), "2"), isNull);
  });

  group("in a formula whose names were swapped", () {
    final display = reads("b + a", {(0, 1): (0, 1), (4, 5): (4, 5)});
    Map<(int, int), String?>? stated(String text) =>
        statedNames(restatedFormula(sum, text, display: display)!);

    test("names left alone keep what they mean, wherever they moved", () {
      expect(stated("b + a + 1"), {(0, 1): "A", (4, 5): "B"});
      expect(stated("2 * b + a"), {(4, 5): "A", (8, 9): "B"});
      expect(stated("b - 1 + a"), {(0, 1): "A", (8, 9): "B"});
    });

    test("a name written over or into is new, also where the text is then "
        "the stored one", () {
      expect(stated("a + b"), isEmpty);
      expect(stated("c + a"), {(4, 5): "B"});
      expect(stated("bc + a"), {(5, 6): "B"});
    });

    test("later edits go on from what was stated", () {
      final once = restatedFormula(sum, "2 * b + a", display: display)!;
      final twice = restatedFormula(once, "2 * b")!;

      expect(twice.authoredField("source")?.authoredString, "2 * b");
      expect(statedNames(twice), {(4, 5): "A"});
      expect(statedNames(restatedFormula(twice, "2")!), isEmpty);
      expect(
        statedNames(restatedFormula(restatedFormula(twice, "2")!, "2 * b")!),
        isEmpty,
      );
    });
  });

  test("a deleted name stays deleted until it is written again", () {
    final broken = formula("a + 1", {(0, 1): null});

    expect(statedNames(restatedFormula(broken, "a + 2")!), {(0, 1): null});
    final without = restatedFormula(broken, " + 2")!;
    expect(statedNames(restatedFormula(without, "a + 2")!), isEmpty);
  });

  test("names that read the same are kept only where it is clear which", () {
    final twins = reads("x - x", {(0, 1): (0, 1), (4, 5): (4, 5)});
    Map<(int, int), String?>? stated(String text) =>
        statedNames(restatedFormula(sum, text, display: twins)!);

    expect(stated("x - x + 1"), {(0, 1): "A", (4, 5): "B"});
    expect(stated("x"), isEmpty);
    expect(stated("x - x - x"), isEmpty);
  });

  test("a quoted name in a text moves with what surrounds it", () {
    final hole = formula(r'"$gold!"', {(2, 6): "A"});
    final display = reads(r'"${`Gold Coin`}!"', {(2, 6): (3, 14)});

    expect(
      statedNames(
        restatedFormula(hole, r'"Hi ${`Gold Coin`}!"', display: display)!,
      ),
      {(6, 17): "A"},
    );
  });

  test("what an entry gave keeps the entry it came from", () {
    final formula = namedRecordOf(skir.formulaUse, {
      "source": textValue("player + gone"),
      "references": formulaReferences({
        (0, 6): "start",
        (9, 13): null,
      }, output: "event"),
    });
    final kept = restatedFormula(
      formula,
      "player + gone + 1",
    )!.authoredField("references")!.authoredItems!.skip(1);

    expect(
      kept.map((item) => item.value.authoredField("output")?.authoredString),
      ["event", "event"],
    );
    expect(kept.first.id, skir.ItemId(value: "reference:0"));
  });

  test("what a variable takes its keys from goes where the variable goes", () {
    final formula = namedRecordOf(skir.formulaUse, {
      "source": textValue("coins + gone"),
      "references": skir.DataValue.createListValue(
        items: [
          for (final references in [
            formulaReferences({(0, 5): "coins", (8, 12): null}),
            formulaReferences(
              {(0, 5): "start"},
              output: "event",
              key: "protagonist",
            ),
          ])
            ...references.authoredItems!,
        ],
      ),
    });
    List<(String?, int?)> keys(String text) => [
      for (final item in restatedFormula(
        formula,
        text,
      )!.authoredField("references")!.authoredItems!)
        if (item.value.authoredField("key")?.authoredString case final key?)
          (
            key,
            item.value
                .authoredField("at")
                ?.authoredField("start")
                ?.authoredInteger
                ?.toInt(),
          ),
    ];

    expect(keys("2 * coins + gone"), [("protagonist", 4)]);
    expect(keys("2 * points + gone"), isEmpty);
  });
}
