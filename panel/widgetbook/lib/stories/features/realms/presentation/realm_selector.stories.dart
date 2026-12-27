import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

import "realm_story.dart";

/// The Realms of Acme in the app bar, each with the state its runtime is in.
@widgetbook.UseCase(
  name: "Realm selector",
  type: RealmSelector,
  path: "Around every page/App bar",
)
Widget realmSelectorUseCase(BuildContext context) {
  final scenario = completeTopologyScenario();
  return Story(
    // On a phone the Realm shows on the page itself.
    presses: StoryWindow.of(context) == StoryWindow.phone
        ? const []
        : context.knobs.startsOpen([Press.first<RealmSelector>()]),
    [
      signedIn(ada, organization: acme),
      showcaseRealm(),
      ...context.knobs.traits("Realms", {
        "Every runtime state": [
          servicesService(
            services: scenario.services,
            topology: scenario.topology,
          ),
        ],
        "Only this one": const [],
      }),
    ],
    at: PanelLocation.route(const RealmRouteTree().realm(showcaseScope)),
  );
}
