import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// What gives way when a row of the People page has little room, such as beside
/// the inspector.
///
/// The roles fold into a number before a name is cut, and that number names them
/// when you point at it. The links have every ticket there is, in the colors of
/// what they give.
@widgetbook.UseCase(
  name: "Rows with little room",
  type: FoldRow,
  path: "Organization/People",
)
Widget peopleRowsUseCase(BuildContext context) {
  final now = clock.now();
  final members = storyMembers(Generator(1), 3);
  skir.JoinCode link(
    int index, {
    required bool once,
    List<skir.OrganizationRole> roles = const [],
  }) => joinCode(
    "$index",
    createdAt: now.subtract(const Duration(days: 1)),
    expiresAt: once ? now.add(const Duration(days: 6)) : null,
    singleUse: once,
    roles: [for (final role in roles) role.roleId],
    createdBy: members[index % members.length].userId,
    uses: once ? 0 : index * 3,
  );
  final [_, admin, editor, writer, moderator, guest] = storyRoles;
  final links = [
    link(0, once: true),
    link(1, once: false),
    link(2, once: true, roles: [editor]),
    link(3, once: false, roles: [writer, guest]),
    link(4, once: false, roles: [admin, writer, moderator]),
    link(5, once: true, roles: [admin, editor, writer, moderator, guest]),
    link(6, once: false, roles: [guest]),
  ];
  return Story(
    [signedIn(ada, organization: acme)],
    at: PanelLocation.component(
      StoryGroups(
        groups: [
          for (final (told, width) in const [
            ("Almost enough room", 620.0),
            ("Beside the inspector", 460.0),
            ("On a phone", 340.0),
          ])
            StoryGroup(told, [
              SizedBox(
                width: width,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final member in members)
                      PeopleRow(
                        id: MemberIdentifier(member.userId),
                        child: MemberFace(member),
                      ),
                    for (final link in links)
                      PeopleRow(
                        id: InviteLinkIdentifier(link.code),
                        child: InviteLinkFace(
                          link,
                          roles: storyRoles,
                          members: members,
                        ),
                      ),
                  ],
                ),
              ),
            ]),
        ],
      ),
    ),
  );
}
