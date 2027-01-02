import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

skir.FormulaTextSpan _span(int start, int end) =>
    skir.FormulaTextSpan(start: start, end: end);

/// What a Realm says about `player + bous`, where nothing is called `bous`.
final _means = skir.FormulaExplanation(
  problems: [
    skir.FormulaTextProblem(
      span: _span(9, 13),
      code: "formula_unknown_name",
      message: "`bous` is unknown",
      needsInput: false,
    ),
  ],
  parts: [
    skir.FormulaTextPart(span: _span(0, 13), type: "Int", from: null),
    skir.FormulaTextPart(span: _span(0, 6), type: "Player", from: "start"),
  ],
  notes: [],
);

/// What a Realm says about `coins + 1` in changes, while an override changes
/// what `coins` reads as.
final _saved = skir.FormulaExplanation(
  problems: [],
  parts: [],
  notes: [
    skir.FormulaTextNote(
      span: _span(0, 5),
      message: "This reads what is saved.",
      other: "coins.current",
    ),
  ],
);

const _names = {
  "bonus": (skir.FormulaCompletionKind.value, "Int"),
  "round": (
    skir.FormulaCompletionKind.function,
    "(value: Decimal, digits: Int) -> Decimal",
  ),
};

final _word = RegExp(r"\w*$");

Future<List<skir.FormulaCompletion>> _complete(String source, int caret) async {
  final word = _word.firstMatch(source.substring(0, caret))!;
  return [
    for (final MapEntry(key: name, value: (kind, detail)) in _names.entries)
      if (name.startsWith(word[0]!))
        skir.FormulaCompletion(
          label: name,
          kind: kind,
          detail: detail,
          insert: name,
          replace: _span(word.start, caret),
          about: name == "round" ? "The nearest number with `digits`" : null,
        ),
  ];
}

/// A formula field that a Realm explains, with every text it asked about and
/// every text that was saved.
final class _Formula {
  _Formula(this.panel, this.asked, this.saved, this.document);

  static Future<_Formula> show(
    WidgetTester tester, {
    String source = "player + bous",
  }) async {
    final asked = <String>[];
    final saved = <String>[];
    final document = ValueNotifier(source);
    addTearDown(document.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 420,
          child: ValueListenableBuilder(
            valueListenable: document,
            builder: (context, source, _) => ValueListenableBuilder(
              valueListenable: _player,
              builder: (context, player, _) => FormulaField(
                source: source,
                title: "Formula",
                wanted: "Int",
                onChanged: saved.add,
                help: FormulaHelp(
                  complete: _complete,
                  explain: (source) async {
                    asked.add(source);
                    return switch (source) {
                      "player + bous" => _means,
                      "coins + 1" => _saved,
                      _ => skir.FormulaExplanation.defaultInstance,
                    };
                  },
                  watch: _watchers[player],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return _Formula(panel, asked, saved, document);
  }

  final PanelDriver panel;
  final List<String> asked;
  final List<String> saved;

  /// The text as the document holds it.
  final ValueNotifier<String> document;

  FieldDriver get field => panel.field("Formula");

  FormulaExplanationDriver get explanation => panel.explanation;

  /// The parts of the text with a line under them.
  List<String> get underlined {
    final found = <String>[];
    final editable = panel.tester.state<EditableTextState>(
      find.byType(EditableText),
    );
    editable.renderEditable.text!.visitChildren((span) {
      if (span is TextSpan &&
          span.text != null &&
          span.style?.decoration == TextDecoration.underline) {
        found.add(span.text!);
      }
      return true;
    });
    return found;
  }

  Future<void> edit(String source, [int? caret]) => field.edit(
    source,
    selection: TextSelection.collapsed(offset: caret ?? source.length),
  );

  Future<void> caretAt(int offset) => edit("player + bous", offset);

  /// Leaves the formula alone long enough to hear what is still wrong.
  Future<void> rest() async {
    await panel.tester.pump(const Duration(seconds: 2));
    await panel.settle();
  }
}

/// The player who is followed, by name.
final _player = ValueNotifier("Ada");
final _watchers = <String, FormulaWatcher>{
  for (final name in ["Ada", "Grace"]) name: (_, _) async => name,
};

void main() {
  tearDown(() => _player.value = "Ada");

  testWidgets("what a part gives follows the run while its formula is open", (
    tester,
  ) async {
    final formula = await _Formula.show(tester);
    await formula.field.focus();
    await formula.caretAt(3);
    await formula.explanation.ask();
    expect(formula.explanation.lines, contains("Ada right now"));

    _player.value = "Grace";
    await formula.panel.settle();
    expect(formula.explanation.lines, contains("Grace right now"));
  });

  testWidgets("what is wrong is underlined once the field is used, and no "
      "longer when its text changes", (tester) async {
    final formula = await _Formula.show(tester);
    expect(formula.asked, isEmpty);

    await formula.field.focus();
    await formula.explanation.answered();
    expect(formula.underlined, ["bous"]);
    expect(formula.explanation.lines, isNull);

    await formula.edit("player + boust");
    expect(formula.underlined, isEmpty);
    await formula.explanation.answered();
    expect(formula.asked, ["player + bous", "player + boust"]);
  });

  testWidgets("a misspelled name is put right by its button", (tester) async {
    final formula = await _Formula.show(tester);
    await formula.field.focus();
    await formula.explanation.answered();

    await formula.panel.activateWithScreenReader("Change it to bonus");
    expect(formula.field.value, "player + bonus");
    expect(formula.saved, ["player + bonus"]);
  });

  testWidgets("one press writes what a note offers in place of what it is "
      "about", (tester) async {
    final formula = await _Formula.show(tester);
    await formula.field.focus();
    await formula.edit("coins + 1");
    await formula.explanation.answered();
    await formula.rest();
    expect(formula.underlined, isEmpty);
    expect(find.text("This reads what is saved."), findsOneWidget);

    await formula.panel.activateWithScreenReader("Use coins.current");
    await formula.explanation.answered();
    expect(formula.field.value, "coins.current + 1");
    expect(formula.saved.last, "coins.current + 1");
    expect(find.text("This reads what is saved."), findsNothing);
  });

  testWidgets("a shortcut says what stands at the caret, and at each place it "
      "moves to, until Escape", (tester) async {
    final formula = await _Formula.show(tester);
    await formula.field.focus();
    await formula.caretAt(11);

    await formula.explanation.ask();
    expect(formula.explanation.lines, contains("bous is unknown"));

    await formula.caretAt(3);
    await formula.panel.settle();
    expect(formula.explanation.lines, [
      "Gives Player",
      "From start",
      "Ada right now",
    ]);
    await formula.caretAt(7);
    await formula.panel.settle();
    expect(formula.explanation.lines, [
      "Adds the right side to the left side.",
      "Gives Int",
      "Ada right now",
    ]);

    await formula.panel.press(LogicalKeyboardKey.escape);
    expect(formula.explanation.lines, isNull);
    expect(formula.field.isFocused, isTrue);
  });

  testWidgets("a mouse that rests on a part says what it is, and nothing once "
      "it left", (tester) async {
    final formula = await _Formula.show(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final text = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    final player = text
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 3),
        )
        .first
        .toRect();

    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(text.localToGlobal(player.center));
    await formula.explanation.answered();
    expect(formula.explanation.lines, contains("From start"));

    await mouse.moveTo(Offset.zero);
    await formula.panel.settle();
    expect(formula.explanation.lines, isNull);
  });

  testWidgets("something unfinished is wrong only once a person rests", (
    tester,
  ) async {
    final formula = await _Formula.show(tester, source: "");
    await formula.field.focus();
    await formula.edit("1 + ");
    await formula.explanation.answered();
    expect(find.text("A value is missing here"), findsNothing);

    await formula.rest();
    expect(find.text("A value is missing here"), findsOneWidget);
  });

  testWidgets("a chosen function gets its brackets and says which argument "
      "comes now, and undo takes it back at once", (tester) async {
    final formula = await _Formula.show(tester, source: "");
    await formula.field.focus();
    await formula.edit("rou");
    await formula.panel.completions.answered();
    await formula.panel.press(LogicalKeyboardKey.enter);
    await formula.panel.settle();
    expect(formula.field.value, "round()");
    expect(formula.field.selection, const TextSelection.collapsed(offset: 6));
    FormulaCallHint? hint() =>
        tester.widget<FormulaPopup>(find.byType(FormulaPopup)).pointing.hint;
    expect(hint()?.current, 0);
    expect(hint()?.about, "The nearest number with `digits`");
    await formula.edit("round(2, )", 9);
    expect(hint()?.current, 1);
    // The help says what comes now, so nothing is wrong yet.
    await formula.rest();
    expect(find.text("A value is missing here"), findsNothing);

    await formula.panel.pressPrimary(LogicalKeyboardKey.keyZ);
    await formula.panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect(formula.field.value, "rou");
  });

  testWidgets("the parts of a snippet are filled in one after another", (
    tester,
  ) async {
    final formula = await _Formula.show(tester, source: "");
    await formula.field.focus();
    await formula.edit("if");
    await formula.panel.completions.answered();
    await formula.panel.press(LogicalKeyboardKey.enter);
    expect(formula.field.value, "if (condition) value else other");
    expect(
      formula.field.selection?.textInside(formula.field.value),
      "condition",
    );

    await formula.panel.press(LogicalKeyboardKey.tab);
    expect(formula.field.selection?.textInside(formula.field.value), "value");
  });

  testWidgets("someone else's change comes in and leaves the caret at its "
      "words, and cannot be undone here", (tester) async {
    final formula = await _Formula.show(tester, source: "level + 1");
    await formula.field.focus();
    await formula.edit("level + 1", 5);

    formula.document.value = "base + level + 1";
    await formula.panel.settle();
    expect(formula.field.value, "base + level + 1");
    expect(formula.field.selection, const TextSelection.collapsed(offset: 12));
    expect(formula.saved, isEmpty);
    await formula.panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect(formula.field.value, "base + level + 1");
  });

  testWidgets("the large editor goes on with the same text, selection and "
      "undo, and so does the field after it", (tester) async {
    final formula = await _Formula.show(tester, source: "bonus * 2");
    await formula.field.focus();
    await formula.edit("bonus * 20");
    await formula.edit("bonus * 20", 5);

    await formula.panel.activateWithScreenReader("Write in a larger editor");
    final large = find.byType(FormulaWorkshop);
    expect(large, findsOneWidget);
    expect(formula.field.isFocused, isTrue);
    expect(formula.field.selection, const TextSelection.collapsed(offset: 5));

    await formula.panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect(formula.field.value, "bonus * 2");
    await formula.edit("bonus * 2 + 1");

    await formula.panel.activateWithScreenReader("Done");
    await formula.panel.settle();
    expect(large, findsNothing);
    expect(formula.field.value, "bonus * 2 + 1");
    expect(formula.saved.last, "bonus * 2 + 1");
    expect(formula.field.isFocused, isTrue);
  });

  testWidgets("the large editor suggests what comes next and Enter takes it", (
    tester,
  ) async {
    final formula = await _Formula.show(tester, source: "");
    await formula.field.focus();
    await formula.panel.activateWithScreenReader("Write in a larger editor");
    expect(find.byType(FormulaWorkshop), findsOneWidget);

    await formula.edit("bon");
    await formula.panel.completions.answered();
    await formula.panel.press(LogicalKeyboardKey.enter);
    expect(formula.field.value, "bonus");
    await formula.rest();
  });
}
