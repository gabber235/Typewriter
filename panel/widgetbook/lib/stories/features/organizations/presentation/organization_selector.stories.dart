import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The start of the app bar says in which organization and Realm a person is.
/// Each opens the others, every Realm with the state its runtime is in, and
/// picking one goes there.
@widgetbook.UseCase(
  name: "Organization and Realm",
  type: OrganizationSelector,
  path: "Around every page/App bar and sidebar",
)
Widget organizationAndRealmUseCase(BuildContext context) {
  final open = context.knobs.object.segmented(
    label: "Open",
    options: const ["Realms", "Organizations", "Neither"],
    initialOption: "Realms",
  );
  final others = open == "Organizations"
      ? context.knobs.object.dropdown(
          label: "Other organizations",
          options: const ["None", "Few", "Many"],
          initialOption: "Few",
        )
      : "Few";
  final scenario = completeTopologyScenario();
  return Story(
    [
      signedIn(
        ada,
        organization: acme,
        others: storyOrganizations(
          Generator(context.knobs.seed()),
          switch (others) {
            "Few" => 4,
            "Many" => 30,
            _ => 1,
          },
        ).skip(1).toList(),
      ),
      showcaseRealm(),
      everyRealmOpens,
      servicesService(services: scenario.services, topology: scenario.topology),
    ],
    presses: switch (open) {
      // On a phone the Realm shows on the page itself.
      "Realms" when StoryWindow.of(context) != StoryWindow.phone => [
        Press.first<RealmSelector>(),
      ],
      "Organizations" => [Press.first<OrganizationSelector>()],
      _ => const [],
    },
    at: PanelLocation.route(const RealmRouteTree().realm(showcaseScope)),
  );
}
