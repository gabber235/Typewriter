import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _amount = valueAt("reward", ["amount"]);
final _source = valueAt("reward", ["amount", "formula", "source"]);

/// The inspected formula `start.bounty`, whose value only some ways bring until
/// an input called `bounty` gives it. Its creator reads it as [_Uncertain.shown].
final class _Uncertain {
  _Uncertain(this.panel, this.workspace, this.asked);

  /// The Realm answers with [fixes] in turn, and with the last from then on. It
  /// has none for null, and fails for an error.
  static Future<_Uncertain> show(
    WidgetTester tester, {
    required List<Object? Function(AuthoringDocument saved)> fixes,
    String shown = "start.bounty",
  }) async {
    final saved = computedReward(
      "start.bounty",
      references: formulaReferences({(0, 5): "start"}),
    );
    final panel = await tester.pumpPanel(adaServing(saved));
    final offered = [for (final fix in fixes) fix(saved)];
    final asked = <String>[];
    final realm = panel.world.requireRealm
      ..answerDisplayFormula = ((_) async =>
          skir.DisplayFormulaResponse.createDisplay(
            text: switch (panel.working.read(_source)) {
              PortablePathValue(:final value)
                  when value.authoredString != "start.bounty" =>
                value.authoredString!,
              _ => shown,
            },
            names: [],
          ))
      ..answerExplainFormula = ((request) async =>
          _explained(request.source, wrong: shown))
      ..answerPrepareInputFixes = (request) async {
        asked.add(request.source);
        final fix = offered.length > 1 ? offered.removeAt(0) : offered.single;
        return switch (fix) {
          final skir.PreparedEdit edit =>
            skir.PrepareInputFixesResponse.createFixes(
              items: [
                skir.FormulaInputFix(
                  name: "bounty",
                  asked: [_amount.resource],
                  waiting: [_amount],
                  text: "bounty",
                  edit: edit,
                ),
              ],
            ),
          null => skir.PrepareInputFixesResponse.createFixes(items: []),
          final Error failure => throw failure,
          _ => throw ArgumentError.value(fix),
        };
      };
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
    return _Uncertain(panel, workspace, asked);
  }

  final PanelDriver panel;
  final RealmEditing workspace;

  /// The texts fixes were asked for.
  final List<String> asked;

  FieldDriver get field => panel.field("Amount formula");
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

skir.ExplainFormulaResponse _explained(
  String source, {
  required String wrong,
}) => skir.ExplainFormulaResponse.createExplanation(
  problems: [
    if (source == wrong)
      skir.FormulaTextProblem(
        span: skir.FormulaTextSpan(start: 0, end: source.length),
        code: "formula_output_sometimes",
        message: "Only some ways to get here bring `bounty`",
        needsInput: true,
      ),
  ],
  parts: const [],
  notes: const [],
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
      fixes: [(saved) => _writing(saved, "bounty")],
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
      fixes: [
        (_) => _writing(computedReward("start.other"), "bounty"),
        (saved) => _writing(saved, "bounty"),
      ],
    );
    await formula.field.focus();
    await formula.panel.explanation.answered();

    await formula.pressFix();
    expect(formula.stored, "start.bounty");

    await formula.pressFix();
    expect(formula.stored, "bounty");
  });

  testWidgets("a formula that names something renamed since is fixed as its "
      "creator reads it", (tester) async {
    final formula = await _Uncertain.show(
      tester,
      shown: "opening.bounty",
      fixes: [(saved) => _writing(saved, "bounty")],
    );
    expect(formula.field.value, "opening.bounty");

    await formula.field.focus();
    await formula.panel.explanation.answered();

    expect(formula.asked, ["opening.bounty"]);
    await formula.pressFix();
    expect(formula.stored, "bounty");
  });

  testWidgets("a formula that had no fix is asked about again once its creator "
      "comes back to it", (tester) async {
    final formula = await _Uncertain.show(
      tester,
      fixes: [(_) => null, (saved) => _writing(saved, "bounty")],
    );
    await formula.field.focus();
    await formula.panel.explanation.answered();
    expect(formula.fix, findsNothing);

    FocusManager.instance.primaryFocus?.unfocus();
    await formula.panel.settle();
    await formula.field.focus();
    await formula.panel.explanation.answered();

    expect(formula.fix, findsOneWidget);
  });

  testWidgets("a question for fixes that fails can be asked again", (
    tester,
  ) async {
    final formula = await _Uncertain.show(
      tester,
      fixes: [
        (_) => StateError("The realm is away"),
        (saved) => _writing(saved, "bounty"),
      ],
    );
    await formula.field.focus();
    await formula.panel.explanation.answered();
    expect(formula.fix, findsNothing);

    await formula.panel.tabTo("Try again");
    await formula.panel.press(LogicalKeyboardKey.enter);
    await formula.panel.settle();

    expect(formula.fix, findsOneWidget);
  });
}
