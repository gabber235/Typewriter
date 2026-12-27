import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Styled text",
  type: StyledTextPreview,
  path: "Inspector/Layout and text",
)
Widget styledTextPreviewUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    const StyledTextPreview(
      runs: [
        StyledTextRun("Welcome aboard, "),
        StyledTextRun("Ann", color: Color(0xFFFFAA00), bold: true),
        StyledTextRun("!\nThe "),
        StyledTextRun("ferry", color: Color(0xFF55FFFF), italic: true),
        StyledTextRun(" leaves "),
        StyledTextRun("late", strikethrough: true),
        StyledTextRun(" "),
        StyledTextRun("soon", underlined: true),
        StyledTextRun(". Password: "),
        StyledTextRun("hidden", obfuscated: true),
        StyledTextRun(". Press "),
        StyledTextRun("key.jump", placeholder: true),
      ],
    ),
  ),
);

/// Text the Realm computes, such as the preview of a chat message.
@widgetbook.UseCase(
  name: "Text computed by the Realm",
  type: PortablePresentationRenderer,
  path: "Inspector/Layout and text",
)
Widget computedTextUseCase(BuildContext context) {
  final answers = context.knobs.boolean(label: "Answers", initialValue: true);
  return Story(
    const [],
    at: PanelLocation.component(_ComputedPreview(answers: answers)),
  );
}

class _ComputedPreview extends HookWidget {
  const _ComputedPreview({required this.answers});

  final bool answers;

  @override
  Widget build(BuildContext context) {
    final host = useMemoized(() => _computedHost(answers: answers), [answers]);
    useEffect(() => host.dispose, [host]);
    return PortablePresentationRenderer(host: host);
  }
}

BoundPresentationHost _computedHost({required bool answers}) {
  final invocation = skir.InvocationId(value: "preview");
  final text = skir.DataValue.wrapStringValue("Welcome aboard, Ann!");
  return BoundPresentationHost(
    catalog: skir.EditorCatalog.defaultInstance.asTrustedLocalCatalog(),
    root: () => presentationNode(
      "preview",
      skir.PresentationElement.createComputedText(
        capability: skir.CapabilityId(value: "preview"),
        payload: skir.ExpressionNode.wrapLiteral(text),
      ),
    ),
    bindings: const [],
    budget: skir.EvaluationBudget(maxSteps: 1000, maxCollectionItems: 100),
    capabilities: PortablePresentationCapabilities(
      compute:
          ({
            required capabilityId,
            required payload,
            required expectedResultType,
          }) async => answers
          ? skir.ComputationResult.createSuccess(
              invocationId: invocation,
              value: _record({
                "runs": skir.DataValue.createListValue(
                  items: [
                    for (final (index, run) in [
                      ("Welcome aboard, ", 0xFFFFFFFF),
                      ("Ann", 0xFFFFAA00),
                      ("!", 0xFFFFFFFF),
                    ].indexed)
                      skir.ListItem(
                        id: skir.ItemId(value: "$index"),
                        value: _record({
                          "text": skir.DataValue.wrapStringValue(run.$1),
                          "color": skir.DataValue.wrapInteger("${run.$2}"),
                          "bold": skir.DataValue.wrapBoolean(index == 1),
                        }),
                      ),
                  ],
                ),
              }),
            )
          : skir.ComputationResult.createPermissionDeniedError(
              invocationId: invocation,
              message: "You may not preview this",
            ),
    ),
  );
}

skir.DataValue _record(Map<String, skir.DataValue> fields) =>
    skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    );
