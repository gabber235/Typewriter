import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// What can be done below a formula that reads two values only some ways bring.
@widgetbook.UseCase(
  name: "Values only some ways bring",
  type: FormulaFixes,
  path: "Inspector/Problems and conflicts",
)
Widget formulaFixesUseCase(BuildContext context) => _uncertain(
  (_) async => [
    _fix(
      "bounty",
      "Adds the input `bounty` to Pay. The formula then reads "
          "`bounty + tip`. Still to fill in on the link from Thief.",
    ),
    _fix("tip", "Reads the input `tip`, which is there already."),
  ],
);

/// What is left below a formula when nobody could tell what fixes it.
@widgetbook.UseCase(
  name: "Nobody could look",
  type: FormulaFixes,
  path: "Inspector/Problems and conflicts",
)
Widget formulaFixesUnavailableUseCase(BuildContext context) =>
    _uncertain((_) async => throw StateError("The realm is away"));

Widget _uncertain(FormulaFixer fix) => Story(
  const [],
  at: PanelLocation.component(SizedBox(width: 380, child: _Written(fix))),
  // The fixes show while a person is in the field.
  presses: [Press.on("Reward")],
);

class _Written extends HookWidget {
  const _Written(this.fix);

  final FormulaFixer fix;

  @override
  Widget build(BuildContext context) {
    final source = useState("start.bounty + tip");
    return FormulaField(
      source: source.value,
      title: "Reward",
      onChanged: (text) => source.value = text,
      help: FormulaHelp(
        explain: (source) async => skir.FormulaExplanation(
          problems: [
            if (source.startsWith("start.bounty"))
              skir.FormulaTextProblem(
                span: skir.FormulaTextSpan(start: 0, end: 12),
                code: "formula_output_sometimes",
                message: "Only some ways to get here bring `bounty`",
                needsInput: true,
              ),
          ],
          parts: const [],
          notes: const [],
        ),
        fix: fix,
      ),
    );
  }
}

FormulaFix _fix(String name, String detail) =>
    FormulaFix(label: "Ask for $name", detail: detail, apply: () => true);
