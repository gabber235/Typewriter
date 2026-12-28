import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// What a person has selected when the story shows.
enum _Selected {
  nothing("Nothing"),
  request("Someone who wants to join"),
  requests("Everyone who wants to join"),
  founder("The founder"),
  member("A member"),
  members("Several members"),
  link("An invite link"),
  links("Every invite link"),
  mixed("A request and a member");

  const _Selected(this.label);

  final String label;
}

/// The People page of Acme, as Ada sees it.
///
/// The service keeps every change, so letting in, declining, changing roles,
/// inviting and revoking can be clicked through. The buttons below the page
/// select on it, the way a person can.
@widgetbook.UseCase(
  name: "People page",
  type: PeoplePage,
  path: "Organization/People",
)
Widget peoplePageUseCase(BuildContext context) {
  final waiting = context.knobs.object.dropdown(
    label: "Want to join",
    options: const ["Nobody", "A few", "Many"],
    initialOption: "A few",
  );
  final size = context.knobs.object.dropdown(
    label: "Organization",
    options: const ["Just begun", "A team", "Large"],
    initialOption: "A team",
  );
  final page = context.knobs.object.dropdown(
    label: "Page",
    options: const ["Loaded", "Loading", "Failed"],
    initialOption: "Loaded",
  );
  final generator = Generator(context.knobs.seed());
  final requests = storyJoinRequests(generator, switch (waiting) {
    "Nobody" => 0,
    "Many" => 40,
    _ => 3,
  });
  final members = storyMembers(generator, switch (size) {
    "Just begun" => 1,
    "Large" => 60,
    _ => 6,
  });
  final links = storyJoinCodes(generator, size == "Just begun" ? 0 : 3);
  final loaded = page == "Loaded";
  List<PeopleIdentifier> peopleOf(_Selected selected) => switch (selected) {
    _Selected.nothing => const [],
    _Selected.request => requests.take(1).map(_request).toList(),
    _Selected.requests => requests.map(_request).toList(),
    _Selected.founder => members.take(1).map(_member).toList(),
    _Selected.member => members.skip(1).take(1).map(_member).toList(),
    _Selected.members => members.take(4).map(_member).toList(),
    _Selected.link => links.take(1).map(_link).toList(),
    _Selected.links => links.map(_link).toList(),
    _Selected.mixed => [
      ...requests.take(1).map(_request),
      ...members.take(1).map(_member),
    ],
  };
  // Only what this page has, and each of it once.
  final selections = <_Selected>[];
  if (loaded) {
    final seen = <Set<PeopleIdentifier>>[];
    for (final selected in _Selected.values) {
      final people = peopleOf(selected).toSet();
      if (seen.any((it) => setEquals(it, people))) continue;
      seen.add(people);
      selections.add(selected);
    }
  }
  return Story(
    [
      signedIn(ada, organization: acme),
      membershipService(
        roles: storyRoles,
        members: loaded ? members : null,
        joinCodes: links,
        joinRequests: requests,
        failure: page == "Failed"
            ? StateError("The membership service is unreachable")
            : null,
        commandFailure: context.knobs.boolean(label: "Changes are refused")
            ? StateError("The membership service is unreachable")
            : null,
      ),
      latency(const Duration(milliseconds: 700)),
    ],
    at: PanelLocation.route(organizationPage(const PeopleRoute())),
    states: selections.length < 2
        ? null
        : WorldStates(
            names: [for (final selected in selections) selected.label],
            current: (ref) {
              final now = ref.watch(selectionProvider).toSet();
              return selections.indexWhere(
                (selected) => setEquals(peopleOf(selected).toSet(), now),
              );
            },
            go: (world, state) => world.container
                .read(selectionProvider.notifier)
                .selectAll(peopleOf(selections[state])),
          ),
  );
}

PeopleIdentifier _request(skir.OrganizationJoinRequest request) =>
    JoinRequestIdentifier(request.requestId);
PeopleIdentifier _member(skir.OrganizationMember member) =>
    MemberIdentifier(member.userId);
PeopleIdentifier _link(skir.JoinCode link) => InviteLinkIdentifier(link.code);

/// The card behind the main button of the People page.
@widgetbook.UseCase(
  name: "Invite people",
  type: InvitePeople,
  path: "Organization/People",
)
Widget invitePeopleUseCase(BuildContext context) {
  final generator = Generator(1);
  return Story(
    presses: context.knobs.startsOpen([Press.first<InvitePeople>()]),
    [
      signedIn(ada, organization: acme),
      membershipService(
        roles: storyRoles,
        members: storyMembers(generator, 6),
        joinCodes: storyJoinCodes(generator, 2),
        commandFailure: context.knobs.boolean(label: "Making it fails")
            ? StateError("The membership service is unreachable")
            : null,
      ),
      latency(const Duration(milliseconds: 700)),
    ],
    at: PanelLocation.route(organizationPage(const PeopleRoute())),
  );
}
