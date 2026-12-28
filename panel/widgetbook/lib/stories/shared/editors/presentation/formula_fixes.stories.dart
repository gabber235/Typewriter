import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What can be done below a formula that reads two values only some ways bring.
@widgetbook.UseCase(name: "Formula fixes", type: FormulaFixes)
Widget formulaFixesUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    SizedBox(
      width: 380,
      child: FormulaFixes(
        source: "start.bounty + tip",
        explanation: 1,
        fix: (_) async => [
          _fix(
            "bounty",
            "Adds the input bounty to Pay. The formula then reads bounty + "
                "tip. Still to fill in on the link from Thief.",
          ),
          _fix("tip", "Reads the input tip, which is there already."),
        ],
        onFixed: () {},
      ),
    ),
  ),
);

/// What is left below a formula when nobody could tell what fixes it.
@widgetbook.UseCase(name: "Formula fixes unavailable", type: FormulaFixes)
Widget formulaFixesUnavailableUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    SizedBox(
      width: 380,
      child: FormulaFixes(
        source: "start.bounty",
        explanation: 1,
        fix: (_) async => throw StateError("The realm is away"),
        onFixed: () {},
      ),
    ),
  ),
);

FormulaFix _fix(String name, String detail) =>
    FormulaFix(label: "Ask for $name", detail: detail, apply: () => true);
