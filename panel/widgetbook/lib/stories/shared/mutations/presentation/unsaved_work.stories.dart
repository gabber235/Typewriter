import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/data/shared/unsaved_work.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

final _services = organizationPage(const ServicesRoute());

final _refused = DraftLeft(
  "Name of the lobby server",
  at: _services,
  refused: "Another server already has this name.",
  facts: const [
    WorkFact(label: "You wrote", value: "Survival"),
    WorkFact(label: "It still is", value: "Lobby"),
    WorkFact(label: "The server said", value: "409: The name is taken"),
  ],
);

final _drafts = [
  DraftLeft("Name of the survival server", at: _services),
  DraftLeft("Address of the event server", at: _services),
];

final _unfinished = DraftLeft(
  "Configuration of the test server",
  at: _services,
  needs: "Choose where it runs first.",
);

/// What a person did not save on the other pages of an organization. The button
/// is only there while there is something: save it, try it again, open where it
/// was made or hold to throw it away, until it is all gone. Who signs out before
/// that is asked first.
@widgetbook.UseCase(
  name: "Unsaved work",
  type: UnsavedWorkButton,
  path: "Around every page/App bar and sidebar",
)
Widget unsavedWorkUseCase(BuildContext context) {
  final work = <String, List<Trait>>{
    "A bit of everything": [
      leftDrafts([_refused, ..._drafts, _unfinished]),
      lostAnswer,
      lostInvite,
    ],
    "One draft": [
      leftDrafts([_drafts.first]),
    ],
    "A few drafts": [leftDrafts(_drafts)],
    "Something to fill in": [
      leftDrafts([_unfinished]),
    ],
    "Refused": [
      leftDrafts([_refused]),
    ],
    "No answer": [lostInvite],
    "No answer, but it can be tried again": [lostAnswer],
    "Everything saved": const [],
  };
  final traits = context.knobs.traits("Work", work);
  final showing = context.knobs.object.dropdown(
    label: "Showing",
    options: const [
      "The list",
      "All about one of them",
      "Signing out",
      "Only the button",
    ],
    initialOption: "The list",
  );
  final generator = Generator(1);
  return Story(
    presses: switch (showing) {
      "Signing out" => [
        ...pressesInSidebar(context, [Press.first<UserMenu>()]),
        Press.on("Sign out", held: HoldWeight.light),
      ],
      "Only the button" => const [],
      _ when traits.isEmpty => const [],
      _ => [
        Press.first<UnsavedWorkButton>(),
        if (showing == "All about one of them" &&
            (traits == work["Refused"] ||
                traits == work["A bit of everything"]))
          Press.on(_refused.label),
      ],
    },
    [
      signedIn(ada, organization: acme),
      membershipService(
        roles: storyRoles,
        members: storyMembers(generator, 6),
        joinCodes: storyJoinCodes(generator, 3),
        joinRequests: storyJoinRequests(generator, 3),
      ),
      ...traits,
    ],
    at: PanelLocation.route(organizationPage(const PeopleRoute())),
  );
}
