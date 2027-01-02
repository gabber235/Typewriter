import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

const _usernameOnly = PanelUser(
  id: "builder_42",
  name: "builder_42",
  claims: {"name": null},
);

const _subjectOnly = PanelUser(
  id: "7f3c2a91",
  name: "7f3c2a91",
  claims: {"name": null, "preferred_username": null},
);

/// What stands beside every page: what the Realm holds, the pages of the
/// organization with who waits to join, and at the bottom the player, the
/// person who is signed in and the help. A phone keeps it behind a button.
@widgetbook.UseCase(
  name: "Sidebar",
  type: OrganizationSidebarContent,
  path: "Around every page/App bar and sidebar",
)
Widget organizationSidebarContentUseCase(BuildContext context) {
  final menu = context.knobs.object.segmented(
    label: "Open menu",
    options: const ["None", "Account", "Help"],
    initialOption: "None",
  );
  final requests = context.knobs.object.dropdown(
    label: "Want to join",
    options: const ["Nobody", "A few", "Many"],
    initialOption: "A few",
  );
  final user = menu == "Account"
      ? context.knobs.object.dropdown(
          label: "Signed in with",
          options: const [ada, _usernameOnly, _subjectOnly],
          labelBuilder: (user) => switch (user) {
            _usernameOnly => "Only a username",
            _subjectOnly => "Only an account number",
            _ => "A name and an email address",
          },
        )
      : ada;
  return realmStory(
    context,
    user: user,
    traits: [
      membershipService(
        roles: storyRoles,
        joinRequests: storyJoinRequests(
          Generator(context.knobs.seed()),
          switch (requests) {
            "A few" => 3,
            "Many" => 120,
            _ => 0,
          },
        ),
      ),
    ],
    presses: (_) => switch (menu) {
      "Account" => pressesInSidebar(context, [Press.first<UserMenu>()]),
      "Help" => pressesInSidebar(context, [Press.first<HelpMenu>()]),
      _ => pressesInSidebar(context, const []),
    },
  );
}
