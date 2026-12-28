import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/stories/features/members/membership_story.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// How a whole page arrives when the panel opens: the light passes over it once,
/// and what the page is about, such as its books or its members, comes up one
/// after the other. Titles, the sidebar and small print stay calm. Turn Play
/// again on or off to see it from the start, and use the page at once: nothing
/// waits for the light. Go to another page, open a book in the Library or go
/// back, and the new page arrives the same way.
@widgetbook.UseCase(
  name: "A page arrives",
  type: FirstLight,
  path: "Building blocks/Motion",
)
Widget firstLightUseCase(BuildContext context) {
  final page = context.knobs.object.dropdown(
    label: "Page",
    options: const [
      "Library",
      "A page of a book",
      "Members",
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
        "Members" => [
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
      "Members" => organizationPage(
        MembersRoute(children: const [MemberListRoute()]),
      ),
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
