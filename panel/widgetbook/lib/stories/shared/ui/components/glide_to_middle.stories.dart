import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/support/story.dart";

/// How every list in the panel follows the keyboard and selects several, on a
/// People page that is long.
///
/// Click a row and hold an arrow: the row glides to the middle, turns with
/// every press, and never ends below the button or a heading. A click moves
/// nothing. Shift and a click or an arrow selects a range, Command or Control
/// and a click adds or removes one, and dragging the mouse over the rows
/// selects them too. A click beside the rows lets go.
@widgetbook.UseCase(
  name: "A long list",
  type: FollowsFocus,
  path: "Around every page/Keyboard",
)
Widget longListUseCase(BuildContext context) {
  final generator = Generator(context.knobs.seed());
  return Story([
    signedIn(ada, organization: acme),
    membershipService(
      roles: storyRoles,
      members: storyMembers(generator, 60),
      joinCodes: storyJoinCodes(generator, 8),
      joinRequests: storyJoinRequests(generator, 12),
    ),
  ], at: PanelLocation.route(organizationPage(const PeopleRoute())));
}
