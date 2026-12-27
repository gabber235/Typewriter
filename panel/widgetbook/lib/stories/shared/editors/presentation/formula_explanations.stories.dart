import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Focus the field to see what is wrong. Rest the mouse on a name, or press
/// Control and I, to read what it is.
@widgetbook.UseCase(
  name: "Formula explanation",
  type: FormulaExplanationOverlay,
  path: "Inspector/Fields",
)
Widget formulaExplanationUseCase(BuildContext context) => Story(
  const [],
  presses: context.knobs.startsOpen([Press.resting<EditableText>(from: 20)]),
  at: PanelLocation.component(
    SizedBox(
      width: 420,
      child: FormulaCompletionScope(
        complete: (_, _) async => const [],
        explain: (source) async => _explained(source),
        child: FormulaCompletionField(
          text: "player + missing_name",
          builder: (completion) => EditorTextField(
            semanticLabel: "Formula",
            controller: completion?.controller,
            inputFieldController: completion?.inputFieldController,
            keys: FieldKeys(typing: completion?.actions ?? const []),
            onChanged: (_) => completion?.typed(),
          ),
        ),
      ),
    ),
  ),
);

/// Knows `player`, which the entry `start` gave, and no other name.
skir.FormulaExplanation _explained(String source) {
  final names = RegExp("[a-z_]+").allMatches(source);
  skir.FormulaTextSpan span(Match name) =>
      skir.FormulaTextSpan(start: name.start, end: name.end);
  return skir.FormulaExplanation(
    problems: [
      for (final name in names)
        if (name[0] != "player")
          skir.FormulaTextProblem(
            span: span(name),
            code: "formula_unknown_name",
            message: "`${name[0]}` is unknown",
          ),
    ],
    parts: [
      for (final name in names)
        if (name[0] == "player")
          skir.FormulaTextPart(span: span(name), type: "Player", from: "start"),
    ],
  );
}
