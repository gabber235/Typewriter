import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/stories/features/members/membership_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The organization the story's user can switch to from the breadcrumbs.
final globex = organization("Globex");

/// The app bar of an open Realm with search growing out of it: organization
/// and Realm breadcrumbs, the player, the Realm inbox, the interaction mode
/// and, in a compact window, the sidebar button. Narrower windows collapse its
/// items in their order.
///
/// Search starts open; closed, it opens with the button or its shortcut. In a Realm it finds the
/// Realm's own resources, what can be created and the places to go; on an
/// organization page it finds the user's organizations, the organization's
/// Realms in every runtime state and the command that creates an organization.
@widgetbook.UseCase(
  name: "App bar search",
  type: AppBarPalette,
  path: "Around every page/App bar",
)
Widget appBarPaletteUseCase(BuildContext context) {
  final place = context.knobs.object.segmented(
    label: "Open in",
    options: const ["Realm", "Organization page"],
    initialOption: "Realm",
  );
  final generator = Generator(context.knobs.seed());
  final windows = context.knobs.traits("Window", {
    "Desktop": const [],
    "Narrow": [window(const Size(900, 700))],
    "Compact": const [compact],
    "Phone": [window(const Size(390, 780))],
    "Small phone": [window(const Size(340, 600))],
  });
  final presses = context.knobs.startsOpen([Press.on("Search")]);
  if (place == "Realm") {
    return Story([
      signedIn(ada, organization: acme, others: [globex]),
      showcaseRealm(),
      ...windows,
    ], presses: presses);
  }
  final scenario = completeTopologyScenario();
  return Story(
    [
      signedIn(
        ada,
        organization: acme,
        others: storyOrganizations(generator, 4).skip(1).toList(),
      ),
      servicesService(services: scenario.services, topology: scenario.topology),
      ...windows,
    ],
    presses: presses,
    at: PanelLocation.route(organizationPage(const ServicesRoute())),
  );
}
