import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

skir.FormulaTextSpan _span(int start, int end) =>
    skir.FormulaTextSpan(start: start, end: end);

/// What a Realm says about `player + boun`, where nothing is called `boun`.
final _means = skir.FormulaExplanation(
  problems: [
    skir.FormulaTextProblem(
      span: _span(9, 13),
      code: "formula_unknown_name",
      message: "`boun` is unknown",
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

/// A formula field that a Realm explains, with every text it asked about.
final class _Formula {
  _Formula(this.panel, this.asked);

  static Future<_Formula> show(WidgetTester tester) async {
    final asked = <String>[];
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 420,
          child: FormulaCompletionScope(
            complete: (_, _) async => const [],
            explain: (source) async {
              asked.add(source);
              return switch (source) {
                "player + boun" => _means,
                "coins + 1" => _saved,
                _ => skir.FormulaExplanation.defaultInstance,
              };
            },
            child: FormulaCompletionField(
              text: "player + boun",
              builder: (completion) => EditorTextField(
                semanticLabel: "Formula",
                controller: completion?.controller,
                inputFieldController: completion?.inputFieldController,
                textFieldActions: completion?.actions,
                onChanged: (_) => completion?.typed(),
              ),
            ),
          ),
        ),
      ),
    );
    return _Formula(panel, asked);
  }

  final PanelDriver panel;
  final List<String> asked;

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

  Future<void> caretAt(int offset) => field.edit(
    "player + boun",
    selection: TextSelection.collapsed(offset: offset),
  );
}

void main() {
  testWidgets("what is wrong is underlined once the field is used, and no "
      "longer when its text changes", (tester) async {
    final formula = await _Formula.show(tester);
    expect(formula.asked, isEmpty);

    await formula.field.focus();
    await formula.explanation.answered();
    expect(formula.underlined, ["boun"]);
    expect(formula.explanation.lines, isNull);

    await formula.field.edit("player + bount");
    expect(formula.underlined, isEmpty);
    await formula.explanation.answered();
    expect(formula.asked, ["player + boun", "player + bount"]);
  });

  testWidgets("a shortcut says what stands at the caret, and at each place it "
      "moves to, until Escape", (tester) async {
    final formula = await _Formula.show(tester);
    await formula.field.focus();
    await formula.caretAt(11);

    await formula.explanation.ask();
    expect(formula.explanation.lines, ["`boun` is unknown"]);

    await formula.caretAt(3);
    expect(formula.explanation.lines, ["player  Player", "From start"]);
    await formula.caretAt(7);
    expect(formula.explanation.lines, ["player + boun  Int"]);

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
    expect(formula.explanation.lines, ["player  Player", "From start"]);

    await mouse.moveTo(Offset.zero);
    await formula.panel.settle();
    expect(formula.explanation.lines, isNull);
  });

  testWidgets("one press writes what a note offers in place of what it is "
      "about", (tester) async {
    final formula = await _Formula.show(tester);
    await formula.field.focus();
    await formula.field.edit("coins + 1");
    await formula.explanation.answered();
    expect(formula.underlined, isEmpty);
    expect(find.text("This reads what is saved."), findsOneWidget);

    await formula.panel.tabTo("Use coins.current");
    await formula.panel.press(LogicalKeyboardKey.enter);
    await formula.explanation.answered();
    expect(formula.field.value, "coins.current + 1");
    expect(formula.field.isFocused, isTrue);
    expect(find.text("Use coins.current"), findsNothing);
  });
}
