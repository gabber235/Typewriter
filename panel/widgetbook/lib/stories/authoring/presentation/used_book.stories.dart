import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// A book with as many uses as asked, where every other one leaves its width
/// open.
ReusedBookFixture _gate(BuildContext context) {
  final uses = context.knobs.int.slider(
    label: "Uses",
    initialValue: 3,
    min: 1,
    max: 40,
  );
  return ReusedBookFixture({
    for (var index = 1; index <= uses; index++)
      "Gate $index": index.isOdd ? "$index" : null,
  });
}

Widget _scene(
  ReusedBookFixture gate,
  Widget Function(RealmEditing workspace, AuthoredResourceCommands commands)
  builder,
) => Story(
  [...adaServing(gate.document), RealmIsOpen(storyRealmScope)],
  at: PanelLocation.component(
    SizedBox(
      width: 380,
      child: RealmEditingScene(
        builder: (context, workspace, commands) =>
            SingleChildScrollView(child: builder(workspace, commands)),
      ),
    ),
  ),
);

/// Every use of a book, with what it fills in.
@widgetbook.UseCase(
  name: "Uses of a book",
  type: UsesTable,
  path: "Inspector/Fields",
)
Widget usesTableStory(BuildContext context) {
  final gate = _gate(context);
  return _scene(
    gate,
    (workspace, commands) => HookBuilder(
      builder: (context) {
        final binding = useMemoized(() => workspace.attach(gate.book), [
          workspace,
        ]);
        useEffect(() => binding.detach, [binding]);
        useListenable(binding);
        return UsesTable(
          binding: binding,
          commands: commands,
          openResource: (_) {},
        );
      },
    ),
  );
}

/// The choice of the use whose values a page shows.
@widgetbook.UseCase(
  name: "View as a use",
  type: ViewAsChoice,
  path: "Inspector/Fields",
)
Widget viewAsChoiceStory(BuildContext context) {
  final gate = _gate(context);
  return _scene(
    gate,
    (workspace, _) =>
        ViewAsChoice(document: workspace.document, page: gate.page),
  );
}

/// What a change that makes the width required asks of the uses without one.
@widgetbook.UseCase(
  name: "Uses that need a look",
  type: UsesToLookAt,
  path: "Inspector/Problems and conflicts",
)
Widget usesToLookAtStory(BuildContext context) {
  final gate = _gate(context);
  final edit = AuthoringEdit.fromDocument(gate.document)
    ..set(gate.requiredAt, skir.DataValue.wrapBoolean(true));
  return _scene(
    gate,
    (_, _) => UsesToLookAt(
      before: gate.document,
      after: edit.toDocument(),
      book: gate.book,
    ),
  );
}
