import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// Text fields whose change waits for Apply or Discard: one that is changed,
/// one with nothing to save and one among a named group of changes. The last two
/// were applied, and wait for the Realm or never heard from it.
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
        for (final state in _Change.values)
          StoryGroup(state.label, [_ApplyScenario(state)], stacked: true),
      ],
    ),
  ),
);

enum _Change {
  waits("Changed"),
  nothing("Nothing to save"),
  grouped("A named group of changes"),
  saving("The Realm takes a while to answer"),
  lost("The answer gets lost");

  const _Change(this.label);

  final String label;

  Future<TypedMutationResult> answer(EditorCommit capture) => switch (this) {
    saving => Completer<TypedMutationResult>().future,
    lost => Future.value(
      MutationUncertain(
        message: "The external reply was lost",
        cause: StateError("Scripted reply loss"),
        stackTrace: StackTrace.current,
      ),
    ),
    _ => Future.value(
      MutationSuccess(
        revision: capture.expectedRevision + 1,
        value: capture.rootValue,
      ),
    ),
  };
}

final class _ApplyScenario extends HookWidget {
  const _ApplyScenario(this.change);

  final _Change change;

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
        commit: change.answer,
      ),
      [change],
    );
    final control = useMemoized(owner.bindControl, [owner]);
    useEffect(() {
      if (change == _Change.nothing) return null;
      owner.update(
        editorRootPath,
        skir.DataValue.wrapStringValue("Changed value"),
      );
      if (change case _Change.saving || _Change.lost) control.apply();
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
        if (change == _Change.grouped)
          EditingGroupPanel(workspace: owner.workspace, id: owner.groupId)
        else
          ApplyControls(control: control),
      ],
    );
  }
}
