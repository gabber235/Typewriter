import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The New book button over the Library. Pressing it takes as long as the
/// Takes knob says, then adds a book, or fails.
@widgetbook.UseCase(
  name: "Floating button",
  type: Button,
  path: "Building blocks/Buttons",
)
Widget floatingButtonUseCase(BuildContext context) {
  final fails = context.knobs.boolean(label: "Fails", initialValue: false);
  final seconds = context.knobs.double.slider(
    label: "Takes (seconds)",
    initialValue: 1.5,
    max: 10,
    divisions: 20,
  );
  return Story(
    [signedIn(ada, organization: acme), showcaseRealm()],
    at: PanelLocation.component(
      RealmEditingScene(
        builder: (context, workspace, commands) => _Library(
          workspace: workspace,
          commands: commands,
          beforeCreating: () async {
            await Future<void>.delayed(
              Duration(milliseconds: (seconds * 1000).round()),
            );
            if (fails) {
              throw const ApiException(
                code: 500,
                message: "The server refused the request",
              );
            }
          },
        ),
      ),
    ),
  );
}

/// The Library as its page shows it. The page itself creates a book at once
/// and opens it, which leaves no time to see the button work.
class _Library extends ConsumerWidget {
  const _Library({
    required this.workspace,
    required this.commands,
    required this.beforeCreating,
  });

  final RealmEditing workspace;
  final AuthoredResourceCommands commands;
  final Future<void> Function() beforeCreating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creation = ref
        .watch(resourceCreationFieldsProvider(storyRealmScope, libraryId))
        .firstOrNull;
    if (creation == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResourceHeading(scope: storyRealmScope, resource: libraryId),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.all(context.spacing.space2),
                  child: AuthoredResourceInspection(
                    resource: libraryId,
                    workspace: workspace,
                    commands: commands,
                    role: skir.PresentationRole.workspace,
                    routedResource: libraryId,
                  ),
                ),
              ),
              Positioned(
                right: context.spacing.space4,
                bottom: context.spacing.space4,
                child: Button(
                  label: creation.label,
                  busyLabel: "Creating",
                  icon: const Icon(Icons.add_rounded),
                  strength: ButtonStrength.solid,
                  size: ButtonSize.large,
                  command: ItemCommands.create,
                  onPressed: () async {
                    await beforeCreating();
                    if (!context.mounted) return;
                    await _create(context, ref, creation);
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _create(
    BuildContext context,
    WidgetRef ref,
    ResourceCreationField creation,
  ) async {
    final document = workspace.document;
    final template = document.catalog.resourceCreationTemplate(creation.type)!;
    // A real Realm picks the look of a new book; the test Realm cannot.
    final look = document.resource(showcaseBook.bookId)!.fields;
    await ref
        .read(resourceCreationProvider(storyRealmScope))
        .create(
          context: context,
          request: ResourceCreationRequest(
            type: template.type,
            configuration: template.configuration,
            supplied: [
              skir.FieldValue(
                name: "title",
                value: skir.DataValue.wrapStringValue("New book"),
              ),
              for (final field in look)
                if (field.name case "icon" || "color") field,
            ],
          ),
          creationContext: ownerCreationContext(document, creation.owner),
        );
  }
}
