import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Where the [showcaseRealm] lives: Acme's Realm `main`.
final showcaseScope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

/// The showcase Realm, or [realm], opened at [target] as [user] sees it, with a
/// knob for how the Realm answers, plus [traits] of the story. [presses] tells
/// what to press at the start in a window.
Widget realmStory(
  BuildContext context, {
  SurfaceTarget target = const SurfaceTarget.home(),
  Trait? realm,
  PanelUser user = ada,
  List<Trait> traits = const [],
  List<Press> Function(StoryWindow window)? presses,
}) {
  return Story(
    [
      signedIn(user, organization: acme),
      realm ?? showcaseRealm(),
      ...traits,
      ...realmStates(context),
    ],
    presses: presses?.call(StoryWindow.of(context)) ?? const [],
    at: PanelLocation.route(
      const RealmRouteTree().surface(showcaseScope, target),
    ),
  );
}

/// The Realm knob: how the Realm is doing that the panel shows.
List<Trait> realmStates(BuildContext context) => context.knobs.traits("Realm", {
  "Online": const [],
  "Host offline": const [realmHostStopped],
  "Checking": [servicesService(topologyArrives: false)],
  "Unavailable": [
    servicesService(
      topologyArrives: false,
      failure: StateError("The topology could not be read"),
    ),
  ],
  "Content loading": const [realmDocumentLoads],
  "Content unreadable": [
    realmDocumentFails(StateError("The Realm did not answer")),
  ],
});
