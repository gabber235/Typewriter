import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Choosing what something new belongs to.
///
/// The question comes up while it is created, one after another when it needs
/// more: a page asks which book it goes in, and an entry first asks for its
/// page. Each is one of the Realm or a new one.
@widgetbook.UseCase(
  name: "What it belongs to",
  type: ReferencePickerCandidate,
  path: "Search/Pickers",
)
Widget referencePickerUseCase(BuildContext context) {
  final creating = context.knobs.object.dropdown(
    label: "Creating",
    options: const ["A page from the search", "An entry without a page yet"],
  );
  if (creating == "A page from the search") {
    return Story(
      [signedIn(ada, organization: acme), showcaseRealm()],
      presses: context.knobs.startsOpen([
        Press.on("Search"),
        Press.typing("page"),
        Press.on("page"),
      ]),
    );
  }
  return Story(
    [
      signedIn(ada, organization: acme),
      realmServing(_creation.document(existing: false)),
    ],
    presses: context.knobs.startsOpen([Press.on("Create Entry")]),
    at: const PanelLocation.component(_CreateEntry()),
  );
}

final _creation = ResourceCreationFixture();

class _CreateEntry extends HookConsumerWidget {
  const _CreateEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Button(
    label: "Create Entry",
    strength: ButtonStrength.solid,
    onPressed: () => ref
        .read(resourceCreationProvider(_scope))
        .create(
          context: context,
          request: _creation.request("Entry"),
          creationContext: const CreationContext(),
        ),
  );
}

/// The Realm the story's world seeds.
final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);
