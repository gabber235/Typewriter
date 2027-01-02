import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// Text fields whose change waits for Apply or Discard: one that is changed,
/// one with nothing to save, one among a named group of changes, and one whose
/// answer never comes back. Press Apply on each.
@widgetbook.UseCase(
  name: "Apply and Discard",
  type: ApplyControls,
  path: "Inspector/Actions",
)
Widget applyControlsUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 420,
      groups: [
        for (final (told, changed, group, uncertain) in const [
          ("Changed", true, false, false),
          ("Nothing to save", false, false, false),
          ("A named group of changes", true, true, false),
          ("The answer to Apply gets lost", true, false, true),
        ])
          StoryGroup(told, [
            _ApplyScenario(
              uncertain: uncertain,
              changed: changed,
              group: group,
            ),
          ], stacked: true),
      ],
    ),
  ),
);

final class _ApplyScenario extends HookWidget {
  const _ApplyScenario({
    required this.uncertain,
    required this.changed,
    required this.group,
  });
  final bool uncertain;
  final bool changed;
  final bool group;
  @override
  Widget build(BuildContext context) {
    final owner = useMemoized(
      () => fakeValueEditing(
        document: EditorDocument(
          rootType: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
          catalog: skir.EditorCatalog.defaultInstance.asTrustedLocalCatalog(),
          confirmedValue: skir.DataValue.wrapStringValue("Saved value"),
          revision: 1,
        ),
        commitPolicy: EditorCommitPolicy.applyResource,
        validation: (path, value) => EditorMutationResult.applied(value),
        commit: (capture) async => uncertain
            ? MutationUncertain(
                message: "The external reply was lost",
                cause: StateError("Scripted reply loss"),
                stackTrace: StackTrace.current,
              )
            : MutationSuccess(
                revision: capture.expectedRevision + 1,
                value: capture.rootValue,
              ),
      ),
      [uncertain],
    );
    final control = useMemoized(owner.bindControl, [owner]);
    useEffect(() {
      if (changed) {
        owner.update(
          editorRootPath,
          skir.DataValue.wrapStringValue("Changed value"),
        );
      }
      return null;
    }, [owner]);
    useEffect(
      () => () {
        control.dispose();
        owner.dispose();
      },
      [owner, control],
    );
    useListenable(owner);
    final text = useMemoized(() => TextEditingController(text: "Saved value"), [
      owner,
    ]);
    useEffect(() => text.dispose, [text]);
    final working = owner.value(editorRootPath).valueOrNull?.authoredString;
    useEffect(() {
      if (working != null && text.text != working) {
        text.text = working;
      }
      return null;
    }, [text, working]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditorTextField(
          key: ValueKey(owner),
          controller: text,
          onChanged: (text) => owner.update(
            editorRootPath,
            skir.DataValue.wrapStringValue(text),
          ),
        ),
        if (group)
          EditingGroupPanel(workspace: owner.workspace, id: owner.groupId)
        else
          ApplyControls(control: control),
      ],
    );
  }
}
