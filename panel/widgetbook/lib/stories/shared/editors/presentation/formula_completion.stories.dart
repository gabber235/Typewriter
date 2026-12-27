import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Type a name such as `base`, or press Control and Space.
@widgetbook.UseCase(
  name: "Formula suggestions",
  type: FormulaCompletionField,
  path: "Inspector/Fields",
)
Widget formulaCompletionUseCase(BuildContext context) {
  final delay = context.knobs.double.slider(
    label: "Answer delay in milliseconds",
    initialValue: 50,
    max: 1000,
  );
  return Story(
    const [],
    presses: context.knobs.startsOpen([
      Press.first<EditableText>(),
      Press.typing("base"),
    ]),
    at: PanelLocation.component(
      SizedBox(
        width: context.knobs.double.slider(
          label: "Field width",
          initialValue: 420,
          min: 240,
          max: 800,
        ),
        child: FormulaCompletionScope(
          complete: (source, caret) async {
            await Future<void>.delayed(Duration(milliseconds: delay.round()));
            return _completed(source, caret);
          },
          child: FormulaCompletionField(
            text: "base",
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
}

const _names = {
  "base_reward": "Int",
  "base_bonus": "Decimal",
  "join.event": "PlayerJoinEvent",
  "round": "(value: Decimal, digits: Int) -> Decimal",
  "Rarity": null,
  "if": null,
};

List<skir.FormulaCompletion> _completed(String source, int caret) {
  final word = RegExp(r"\w*$").firstMatch(source.substring(0, caret))!;
  return [
    for (final MapEntry(key: name, value: detail) in _names.entries)
      if (name.startsWith(word[0]!))
        skir.FormulaCompletion(
          label: name,
          kind: switch (name) {
            "round" => skir.FormulaCompletionKind.function,
            "Rarity" => skir.FormulaCompletionKind.type,
            "if" => skir.FormulaCompletionKind.keyword,
            _ => skir.FormulaCompletionKind.value,
          },
          detail: detail,
          insert: name,
          replace: skir.FormulaTextSpan(start: word.start, end: caret),
        ),
  ];
}
