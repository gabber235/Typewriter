import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// How a whole page arrives when the panel opens: the light passes over it once,
/// and everything on it comes in one wave from the top left to the bottom
/// right, the small print too. The cards of a graph fall onto their dots. The sidebar stays calm. Turn Play again on or
/// off to see it from the start, and use the page at once: nothing waits for
/// the light. Go to another page and it arrives the same way. A page you come
/// back to only gets the light.
@widgetbook.UseCase(
  name: "A page arrives",
  type: FirstLight,
  path: "Building blocks/Loading and motion",
)
Widget firstLightUseCase(BuildContext context) {
  final page = context.knobs.object.dropdown(
    label: "Page",
    options: const [
      "Library",
      "A page of a book",
      "People",
      "Services",
      "Your organizations",
    ],
    initialOption: "Library",
  );
  // Another value starts a new world, whichever it is.
  context.knobs.boolean(label: "Play again");
  final generator = Generator(1);
  if (page == "Your organizations") {
    return Story([
      signedIn(ada, others: storyOrganizations(generator, 3)),
      userBackend(joinRequests: storyUserJoinRequests(generator, 2)),
    ], at: const PanelLocation.route(IndexRoute()));
  }
  final scenario = completeTopologyScenario();
  return Story(
    [
      signedIn(ada, organization: acme),
      ...switch (page) {
        "People" => [
          membershipService(
            roles: storyRoles,
            members: storyMembers(generator, 9),
            joinCodes: storyJoinCodes(generator, 4),
            joinRequests: storyJoinRequests(generator, 4),
          ),
        ],
        "Services" => [
          servicesService(
            services: scenario.services,
            topology: scenario.topology,
          ),
        ],
        _ => [showcaseRealm()],
      },
    ],
    at: PanelLocation.route(switch (page) {
      "People" => organizationPage(const PeopleRoute()),
      "Services" => organizationPage(const ServicesRoute()),
      "Library" => const RealmRouteTree().surface(
        showcaseScope,
        SurfaceTarget.resource(routed: libraryId),
      ),
      _ => const RealmRouteTree().surface(
        showcaseScope,
        SurfaceTarget.resource(routed: showcasePage.pageId),
      ),
    }),
  );
}
