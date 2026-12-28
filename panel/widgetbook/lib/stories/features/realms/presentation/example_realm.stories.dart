import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The panel on the real definitions of the engine and its extensions, with the
/// content of [ExampleRealm]. What is opened shows as a click on it would: at its
/// own place or on the page that holds it, with the inspector beside it.
@widgetbook.UseCase(
  name: "Real definitions",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget exampleRealmUseCase(BuildContext context) {
  final document = ExampleRealm.document;
  final resources = {
    for (final (name, resource) in ExampleRealm.named) name: resource,
  };
  final shown = context.knobs.object.dropdown(
    label: "Opens",
    options: ["Realm home", ...resources.keys],
  );
  final opened = resources[shown];
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(),
      if (opened != null)
        selected([AuthoringResourceIdentifier.inScope(showcaseScope, opened)]),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        showcaseScope,
        opened == null ? const SurfaceTarget.home() : document.open(opened),
      ),
    ),
  );
}
