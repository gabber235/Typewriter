import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _amount = valueAt("reward", ["amount"]);
final _formula = valueAt("reward", ["amount", "formula"]);

/// The inspected amount, in a Realm where a formula can read [names].
final class _Amount {
  _Amount(this.panel, this.workspace);

  static Future<_Amount> show(
    WidgetTester tester, {
    List<String> names = const ["base_bonus", "base_reward"],
    String source = "1",
  }) async {
    final panel = await tester.pumpPanel(adaServing(computedReward(source)));
    final realm = panel.world.requireRealm
      ..answerCompleteFormula = (request) async => _answer(request, names);
    final workspace = await panel.openEditing();
    await panel.showAbove(
      Scaffold(
        body: SingleChildScrollView(
          child: AuthoredResourceInspection(
            resource: _amount.resource,
            workspace: workspace,
            commands: realm.commands,
            commitPolicy: EditorCommitPolicy.applyResource,
          ),
        ),
      ),
    );
    await panel.settle();
    return _Amount(panel, workspace);
  }

  final PanelDriver panel;
  final RealmEditing workspace;

  FieldDriver get field => panel.field("amount formula");
  FormulaCompletionDriver get completions => panel.completions;
  FakeRealm get realm => panel.world.requireRealm;

  /// Types [source] with the caret at [caret], or at the end, and waits for
  /// the answer.
  Future<void> type(String source, {int? caret}) async {
    if (!field.isFocused) await field.type("");
    await field.edit(
      source,
      selection: TextSelection.collapsed(offset: caret ?? source.length),
    );
    await completions.answered();
  }

  skir.DataValue? get stored => switch (workspace.document.read(_amount)) {
    PortablePathValue(:final value) => value,
    _ => null,
  };
}

/// Answers [request] with those of [names] that the word before the caret
/// begins.
skir.CompleteFormulaResponse _answer(
  skir.CompleteFormulaRequest request,
  List<String> names,
) {
  final before = request.source.substring(0, request.caret);
  final start = before.lastIndexOf(" ") + 1;
  final next = request.source.indexOf(" ", request.caret);
  return skir.CompleteFormulaResponse.createCompletions(
    items: [
      for (final name in names)
        if (name.startsWith(before.substring(start)))
          skir.FormulaCompletion(
            label: name,
            kind: skir.FormulaCompletionKind.value,
            detail: "Int",
            insert: name,
            replace: skir.FormulaTextSpan(
              start: start,
              end: next < 0 ? request.source.length : next,
            ),
            about: null,
          ),
    ],
  );
}

void main() {
  testWidgets("the highlighted completion takes the place of the word at the "
      "caret", (tester) async {
    final amount = await _Amount.show(tester);

    await amount.type("base_ * 2", caret: 5);
    expect(amount.completions.offered, ["base_bonus", "base_reward"]);
    expect(amount.completions.highlighted, "base_bonus");
    final asked = amount.realm.formulaCompletions.last;
    expect(asked.at, _formula);
    expect((asked.source, asked.caret), ("base_ * 2", 5));

    await amount.panel.press(LogicalKeyboardKey.arrowDown);
    expect(amount.completions.highlighted, "base_reward");
    await amount.panel.press(LogicalKeyboardKey.enter);
    await amount.completions.answered();

    expect(amount.stored, chainFormula(rewardAmountType, "base_reward * 2"));
    expect(amount.field.value, "base_reward * 2");
    expect(amount.field.isFocused, isTrue);
    expect(amount.field.selection, const TextSelection.collapsed(offset: 11));
    expect(amount.completions.offered, isEmpty);
  });

  testWidgets("a click writes a completion and keeps the caret in the "
      "formula", (tester) async {
    final amount = await _Amount.show(tester);

    await amount.type("base_");
    await amount.completions.choose("base_reward");

    expect(amount.stored, chainFormula(rewardAmountType, "base_reward"));
    expect(amount.field.isFocused, isTrue);
  });

  testWidgets("Escape closes the list and keeps the text and the focus, and "
      "Control and Space opens it again", (tester) async {
    final amount = await _Amount.show(tester);

    await amount.type("base_");
    await amount.panel.press(LogicalKeyboardKey.escape);
    expect(amount.completions.offered, isEmpty);
    expect(amount.field.value, "base_");
    expect(amount.field.isFocused, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await amount.completions.answered();
    expect(amount.completions.offered, ["base_bonus", "base_reward"]);
    expect(amount.field.value, "base_");
  });

  testWidgets("a word that is already a whole name highlights nothing, so Tab "
      "leaves the formula", (tester) async {
    final amount = await _Amount.show(tester, names: ["base", "base_reward"]);

    await amount.type("base");
    expect(amount.completions.offered, ["base", "base_reward"]);
    expect(amount.completions.highlighted, isNull);

    await amount.panel.press(LogicalKeyboardKey.tab);
    expect(amount.completions.offered, isEmpty);
    expect(amount.stored, chainFormula(rewardAmountType, "base"));
  });

  testWidgets("the list follows the word while the Realm is asked again, and "
      "an answer for older text is dropped", (tester) async {
    final amount = await _Amount.show(tester);
    await amount.type("base_");
    final late = <Completer<skir.CompleteFormulaResponse>>[];
    amount.realm.answerCompleteFormula = (_) {
      late.add(Completer());
      return late.last.future;
    };

    await amount.type("base_r");
    expect(amount.completions.offered, ["base_reward"]);
    await amount.type("base_re");
    expect(late, hasLength(2));

    final [first, second] = amount.realm.formulaCompletions.sublist(
      amount.realm.formulaCompletions.length - 2,
    );
    late.last.complete(_answer(second, ["base_reward", "base_refund"]));
    await tester.pump();
    late.first.complete(_answer(first, ["base_rate"]));
    await amount.panel.settle();
    expect(amount.completions.offered, ["base_reward", "base_refund"]);
  });

  testWidgets("a formula nobody wrote yet offers what it can start with", (
    tester,
  ) async {
    final amount = await _Amount.show(tester, source: "");

    await amount.field.type("");
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await amount.completions.answered();
    expect(amount.completions.offered, ["base_bonus", "base_reward"]);
    final asked = amount.realm.formulaCompletions.last;
    expect((asked.source, asked.caret), ("", 0));

    await amount.panel.press(LogicalKeyboardKey.enter);
    await amount.completions.answered();
    expect(amount.stored, chainFormula(rewardAmountType, "base_bonus"));
  });
}
