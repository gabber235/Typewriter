import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The formula is stored as `base_reward + 1`; change the knob to rename what
/// it reads.
@widgetbook.UseCase(
  name: "Formula with current names",
  type: FormulaDisplayScope,
  path: "Inspector/Fields",
)
Widget formulaDisplayUseCase(BuildContext context) {
  final name = context.knobs.string(
    label: "Name of the reward now",
    initialValue: "bounty",
  );
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 420,
        child: FormulaDisplayScope(
          formula: SavedFormula(
            at: skir.ValueLocation(
              resource: skir.ResourceId(value: "total"),
              path: skir.ValuePath(segments: const []),
            ),
            source: "base_reward + 1",
            observation: skir.AuthoringObservationId(value: name),
            display: () async =>
                skir.FormulaDisplay(text: "$name + 1", names: const []),
          ),
          child: Builder(
            builder: (context) => EditorTextField(
              semanticLabel: "Formula",
              text: FormulaDisplayScope.maybeOf(context) ?? "base_reward + 1",
            ),
          ),
        ),
      ),
    ),
  );
}
