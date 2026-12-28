import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _amount = valueAt("reward", ["amount"]);
final _source = valueAt("reward", ["amount", "formula", "source"]);

/// The inspected formula `start.bounty`, whose value only some ways bring until
/// an input called `bounty` gives it.
final class _Uncertain {
  _Uncertain(this.panel, this.workspace);

  /// The Realm answers with [fixes] in turn, and with the last from then on.
  static Future<_Uncertain> show(
    WidgetTester tester, {
    required List<skir.PreparedEdit> Function(AuthoringDocument saved) fixes,
  }) async {
    final saved = computedReward("start.bounty");
    final panel = await tester.pumpPanel(adaServing(saved));
    final offered = fixes(saved);
    final realm = panel.world.requireRealm
      ..answerExplainFormula = ((request) async => _explained(request.source))
      ..answerPrepareInputFixes = (_) async =>
          skir.PrepareInputFixesResponse.createFixes(
            items: [
              skir.FormulaInputFix(
                name: "bounty",
                asked: [_amount.resource],
                waiting: [_amount],
                text: "bounty",
                edit: offered.length > 1 ? offered.removeAt(0) : offered.single,
              ),
            ],
          );
    final workspace = await panel.openEditing();
    await panel.showAbove(
      Scaffold(
        body: SingleChildScrollView(
          child: AuthoredResourceInspection(
            resource: _amount.resource,
            workspace: workspace,
            commands: realm.commands,
          ),
        ),
      ),
    );
    await panel.settle();
    return _Uncertain(panel, workspace);
  }

  final PanelDriver panel;
  final RealmEditing workspace;

  FieldDriver get field => panel.field("amount formula");
  Finder get fix => find.text("Ask for bounty");
  String? get stored => switch (workspace.document.read(_source)) {
    PortablePathValue(:final value) => value.authoredString,
    _ => null,
  };

  Future<void> pressFix() async {
    await panel.tabTo("Ask for bounty");
    await panel.press(LogicalKeyboardKey.enter);
    await panel.explanation.answered();
  }
}

skir.ExplainFormulaResponse _explained(String source) =>
    skir.ExplainFormulaResponse.createExplanation(
      problems: [
        if (source == "start.bounty")
          skir.FormulaTextProblem(
            span: skir.FormulaTextSpan(start: 0, end: source.length),
            code: "formula_output_sometimes",
            message: "Only some ways to get here bring `bounty`",
          ),
      ],
      parts: const [],
    );

/// The change of the formula in [document] to [text].
skir.PreparedEdit _writing(AuthoringDocument document, String text) =>
    (AuthoringEdit.fromDocument(
      document,
    )..set(_source, skir.DataValue.wrapStringValue(text))).prepare();

void main() {
  testWidgets("a value only some ways bring has a button that asks for it, "
      "which says what it changes and leaves the formula right", (
    tester,
  ) async {
    final formula = await _Uncertain.show(
      tester,
      fixes: (saved) => [_writing(saved, "bounty")],
    );
    expect(formula.fix, findsNothing);

    await formula.field.focus();
    await formula.panel.explanation.answered();
    expect(
      find.text(
        "Adds the input bounty to Reward. The formula then reads bounty. "
        "Still to fill in on the link from Reward.",
      ),
      findsOneWidget,
    );

    await formula.pressFix();
    expect(formula.stored, "bounty");
    expect(formula.field.isFocused, isTrue);
    expect(formula.fix, findsNothing);
  });

  testWidgets("a fix for what changed meanwhile changes nothing and is asked "
      "for again", (tester) async {
    final formula = await _Uncertain.show(
      tester,
      fixes: (saved) => [
        _writing(computedReward("start.other"), "bounty"),
        _writing(saved, "bounty"),
      ],
    );
    await formula.field.focus();
    await formula.panel.explanation.answered();

    await formula.pressFix();
    expect(formula.stored, "start.bounty");

    await formula.pressFix();
    expect(formula.stored, "bounty");
  });
}
