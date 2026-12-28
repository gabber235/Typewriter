import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Everyone in three groups, which come and go with what they hold.
class PeopleList extends StatelessWidget {
  const PeopleList({required this.people, super.key});

  final People people;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      ReviewSection(
        title: "Want to join",
        items: people.requests,
        identity: (request) => request.requestId,
        itemBuilder: (_, request) => PeopleRow(
          id: JoinRequestIdentifier(request.requestId),
          child: JoinRequestFace(request),
        ),
      ),
      ReviewSection(
        title: "Members",
        items: people.members,
        identity: (member) => member.userId,
        itemBuilder: (_, member) => PeopleRow(
          id: MemberIdentifier(member.userId),
          child: MemberFace(member),
        ),
      ),
      ReviewSection(
        title: "Invite links",
        items: people.links,
        identity: (link) => link.code,
        itemBuilder: (_, link) => PeopleRow(
          id: InviteLinkIdentifier(link.code),
          child: InviteLinkFace(
            link,
            roles: people.roles,
            members: people.members,
          ),
        ),
      ),
    ],
  );
}

/// Made up members, for the shape of the page while it loads. Whether anyone
/// wants to join is not known yet, so that is not promised.
class PeopleSample extends StatelessWidget {
  const PeopleSample({super.key});

  static const _members = [
    ("Ada Lovelace", ["Admin", "Writer"]),
    ("Grace", ["Editor"]),
    ("Alan Turing", ["Writer"]),
    ("Katherine J.", ["Writer", "Builder"]),
    ("Edsger", ["Guest"]),
  ];

  @override
  Widget build(BuildContext context) => SampleSliver(
    rowHeight: 62,
    builder: (context, rows) => ReviewSection(
      title: "Members",
      items: [for (var row = 0; row < rows; row++) row],
      identity: (row) => row,
      itemBuilder: (_, row) {
        final (name, roles) = _members[row % _members.length];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: PeopleRowFace(
            picture: PersonPicture(PersonLook(name: name, picture: "")),
            title: name,
            below: const Text("Joined 3 months ago"),
            details: RoleNames([
              for (final role in roles)
                skir.OrganizationRole(
                  roleId: skir.recordId("organization_role:$role"),
                  name: role,
                  color: skir.Color.defaultInstance,
                  defaultRole: false,
                  assignable: true,
                  deletable: false,
                ),
            ]),
          ),
        );
      },
    ),
  );
}
