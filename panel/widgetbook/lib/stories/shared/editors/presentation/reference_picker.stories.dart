import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Choosing what a new resource belongs to.
///
/// The question comes up while something is created or linked. Here a page is
/// created from the search of the app bar, and asks which book it goes in: one
/// of the Realm or a new one.
@widgetbook.UseCase(
  name: "Reference picker",
  type: ReferencePickerCandidate,
  path: "Search/Pickers",
)
Widget referencePickerUseCase(BuildContext context) => Story(
  [signedIn(ada, organization: acme), showcaseRealm()],
  presses: context.knobs.startsOpen([
    Press.on("Search"),
    Press.typing("page"),
    Press.on("page"),
  ]),
);

/// Creating an Entry whose required Page and Book the user picks or creates
/// on the way, in a Realm that already holds a compatible Page or none.
@widgetbook.UseCase(
  name: "Creating with a required reference",
  type: ResourceCreationSession,
  path: "Inspector/Actions",
)
Widget resourceCreationFlowUseCase(BuildContext context) {
  final existing = context.knobs.boolean(label: "Compatible current page");
  return Story([
    signedIn(ada, organization: acme),
    realmServing(_creation.document(existing: existing)),
  ], at: PanelLocation.component(_CreateEntry(existing: existing)));
}

final _creation = ResourceCreationFixture();

class _CreateEntry extends HookConsumerWidget {
  const _CreateEntry({required this.existing});

  /// Whether the Entry starts from the Realm's compatible Page.
  final bool existing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    Future<void> create() async {
      busy.value = true;
      try {
        await ref
            .read(resourceCreationProvider(_scope))
            .create(
              context: context,
              request: _creation.request("Entry"),
              creationContext: CreationContext(
                preferredResources: [if (existing) _creation.page],
              ),
            );
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Button(
      label: "Create Entry",
      strength: ButtonStrength.solid,
      onPressed: busy.value ? null : create,
    );
  }
}

/// The Realm the story's world seeds.
final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);
