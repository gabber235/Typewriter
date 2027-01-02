import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// A book that others use: what each use fills in, which of them a page is seen
/// as, and what a change that makes the width required asks of the uses without
/// one. Every other use leaves its width open.
@widgetbook.UseCase(
  name: "Uses of a book",
  type: UsesTable,
  path: "Inspector/Links and uses",
)
Widget usesOfABookUseCase(BuildContext context) {
  final uses = context.knobs.int.slider(
    label: "Uses",
    initialValue: 3,
    min: 1,
    max: 40,
  );
  final gate = ReusedBookFixture({
    for (var index = 1; index <= uses; index++)
      "Gate $index": index.isOdd ? "$index" : null,
  });
  final edit = AuthoringEdit.fromDocument(gate.document)
    ..set(gate.requiredAt, skir.DataValue.wrapBoolean(true));
  return Story(
    [...adaServing(gate.document), RealmIsOpen(storyRealmScope)],
    at: PanelLocation.component(
      RealmEditingScene(
        builder: (context, workspace, commands) => StoryGroups(
          width: 420,
          groups: [
            StoryGroup("Choosing the use a page is seen as", [
              ViewAsChoice(document: workspace.document, page: gate.page),
            ]),
            StoryGroup("What every use fills in", [
              _Uses(gate.book, workspace, commands),
            ], stacked: true),
            StoryGroup("Once the width is required", [
              UsesToLookAt(
                before: gate.document,
                after: edit.toDocument(),
                book: gate.book,
              ),
            ], stacked: true),
          ],
        ),
      ),
    ),
  );
}

class _Uses extends HookWidget {
  const _Uses(this.book, this.workspace, this.commands);

  final skir.ResourceId book;
  final RealmEditing workspace;
  final AuthoredResourceCommands commands;

  @override
  Widget build(BuildContext context) {
    final binding = useMemoized(() => workspace.attach(book), [workspace]);
    useEffect(() => binding.detach, [binding]);
    useListenable(binding);
    return UsesTable(
      binding: binding,
      commands: commands,
      openResource: (_) {},
    );
  }
}
