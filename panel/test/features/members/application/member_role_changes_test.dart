import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _founder = role("founder", name: "Founder", assignable: false);
final _writer = role("writer", name: "Writer");
final _editor = role("editor", name: "Editor");
final _grace = member("Grace", roles: [_founder, _writer]);
final _linus = member("Linus", roles: [_editor]);

typedef _Request = skir.UpdateOrganizationMemberRolesRequest;
typedef _Response = skir.UpdateOrganizationMemberRolesResponse;

void main() {
  final onlyWriter = member("Ken", roles: [_writer]);
  final writerAndEditor = member("Radia", roles: [_writer, _editor]);
  for (final (name, members, role, can) in [
    ("the only role of a member stays", [onlyWriter], _writer, false),
    ("one of two roles can go", [writerAndEditor], _writer, true),
    (
      "a role stays while it is the only one of any of them",
      [writerAndEditor, onlyWriter],
      _writer,
      false,
    ),
    (
      "a role that only the others hold can go",
      [writerAndEditor, onlyWriter],
      _editor,
      true,
    ),
  ]) {
    test(name, () => expect(members.canLose(role), can));
  }

  /// A panel whose server answers each role change when the test says so.
  Future<
    ({
      PanelDriver panel,
      List<_Request> asked,
      List<Completer<_Response>> answers,
      List<String> Function(String name) rolesOf,
    })
  >
  open(WidgetTester tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      membershipBackend(
        roles: [_founder, _writer, _editor],
        members: [_grace, _linus],
      ),
    ]);
    final asked = <_Request>[];
    final answers = <Completer<_Response>>[];
    panel.world.nats.registerHandler(
      _Request.defaultInstance
          .operation(userId: ada.id, organizationId: acme.organizationId)
          .subject,
      (bytes) async {
        asked.add(_Request.serializer.fromBytes(bytes));
        answers.add(Completer());
        return _Response.serializer.toBytes(await answers.last.future);
      },
    );
    final roles = panel.watch(organizationRolesProvider);
    final members = panel.watch(visibleOrganizationMembersProvider);
    await panel.eventually(() {
      expect(roles.read().value, hasLength(3));
      expect(members.read().value, hasLength(2));
    });
    return (
      panel: panel,
      asked: asked,
      answers: answers,
      rolesOf: (name) => [
        for (final role
            in members
                .read()
                .requireValue
                .singleWhere((member) => member.name == name)
                .roles)
          role.name,
      ],
    );
  }

  _Response accepted(int sequence, List<skir.OrganizationMember> members) =>
      _Response.createSuccess(
        members: members,
        event: skir.OrganizationMembersChanged(
          sequence: sequence,
          changes: [
            for (final member in members)
              skir.OrganizationMembersChange.wrapUpdate(member),
          ],
        ),
      );

  testWidgets("a role given to members with different roles shows at once and "
      "keeps their other roles", (tester) async {
    final (:panel, :asked, :answers, :rolesOf) = await open(tester);

    final change = panel.container
        .read(memberRoleChangesProvider.notifier)
        .change([_grace, _linus], _editor, holds: true);
    await panel.eventually(() => expect(asked, hasLength(1)));

    expect(rolesOf("Grace"), ["Founder", "Writer", "Editor"]);
    expect(rolesOf("Linus"), ["Editor"]);
    // The server keeps the founder role by itself and refuses it when asked.
    expect(asked.single.userIds, [_grace.userId]);
    expect(asked.single.roleIds, [_writer.roleId, _editor.roleId]);

    answers[0].complete(
      accepted(2, [
        _grace.withRoles([_founder, _writer, _editor]),
      ]),
    );
    await panel.eventually(() => expect(asked, hasLength(2)));
    expect(asked[1].userIds, [_linus.userId]);
    answers[1].complete(
      accepted(3, [
        _linus.withRoles([_editor]),
      ]),
    );
    await change;
    expect(panel.container.read(memberRoleChangesProvider), isEmpty);
    expect(rolesOf("Grace"), ["Founder", "Writer", "Editor"]);
  });

  testWidgets("changes made while one is sent go out together afterwards", (
    tester,
  ) async {
    final (:panel, :asked, :answers, :rolesOf) = await open(tester);
    final changes = panel.container.read(memberRoleChangesProvider.notifier);

    final first = changes.change([_linus], _writer, holds: true);
    await panel.eventually(() => expect(asked, hasLength(1)));
    await changes.change([_linus], _editor, holds: false);
    await changes.change([_grace], _writer, holds: true);
    expect(rolesOf("Linus"), ["Writer"]);

    answers[0].complete(
      accepted(2, [
        _linus.withRoles([_writer, _editor]),
      ]),
    );
    await panel.eventually(() => expect(asked, hasLength(2)));
    expect(rolesOf("Linus"), ["Writer"]);
    expect(asked[1].userIds, [_linus.userId]);
    expect(asked[1].roleIds, [_writer.roleId]);

    answers[1].complete(
      accepted(3, [
        _linus.withRoles([_writer]),
      ]),
    );
    await panel.eventually(() => expect(asked, hasLength(3)));
    answers[2].complete(accepted(4, [_grace]));
    await first;
    expect(rolesOf("Linus"), ["Writer"]);
  });

  testWidgets("a refused change gives back what the server holds", (
    tester,
  ) async {
    final (:panel, :asked, :answers, :rolesOf) = await open(tester);

    final change = panel.container
        .read(memberRoleChangesProvider.notifier)
        .change([_linus], _writer, holds: true);
    await panel.eventually(() => expect(asked, hasLength(1)));
    expect(rolesOf("Linus"), ["Writer", "Editor"]);

    answers.single.complete(
      _Response.createRolesNotFoundError(roleIds: const []),
    );

    await expectLater(change, throwsA(isA<ApiException>()));
    await panel.eventually(() => expect(rolesOf("Linus"), ["Editor"]));
  });
}
