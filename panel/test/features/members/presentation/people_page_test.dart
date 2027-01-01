import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _scope = "cloud.to.user.ada.organization.acme.members";

final _founder = role("founder", name: "Founder", assignable: false);
final _admin = role("admin", name: "Admin");
final _writer = role("writer", name: "Writer");
final _guest = role("guest", name: "Guest", defaultRole: true);
final _roles = [_founder, _admin, _writer, _guest];

final _grace = joinRequest(
  "grace",
  name: "Grace",
  email: "grace@typewriter.test",
);
final _linus = joinRequest("linus", name: "Linus");

void main() {
  Future<PanelDriver> open(
    WidgetTester tester, {
    List<skir.OrganizationMember> members = const [],
    List<skir.OrganizationJoinRequest> requests = const [],
    List<skir.JoinCode> links = const [],
    List<Trait> more = const [],
  }) => tester.pumpPanel([
    signedIn(ada, organization: acme),
    membershipService(
      roles: _roles,
      members: members,
      joinRequests: requests,
      joinCodes: links,
    ),
    ...more,
  ], at: peoplePage());

  /// The row that reads [text], not the inspector about the same.
  Finder row(String text) =>
      find.descendant(of: find.byType(PeopleRow), matching: find.text(text));

  Future<void> select(PanelDriver panel, List<String> names) async {
    for (final (index, name) in names.indexed) {
      if (index > 0) {
        await panel.tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await panel.tapOn(row(name));
      if (index > 0) {
        await panel.tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
    }
  }

  InspectorDriver inspector(WidgetTester tester) => InspectorDriver(tester);

  ToggleChip chip(WidgetTester tester, String name) =>
      tester.widget<ToggleChip>(find.widgetWithText(ToggleChip, name));

  group("the list", () {
    testWidgets("tells who wants to join, who is in and what each link does", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [
          member("Ken", roles: [_founder, _writer]),
        ],
        requests: [_grace],
        links: [
          joinCode("one", roles: [_writer.roleId, _admin.roleId]),
          joinCode("two", singleUse: false),
        ],
      );

      expect(
        panel.headings,
        containsAllInOrder([
          startsWith("People"),
          "Want to join",
          "Members",
          "Invite links",
        ]),
      );
      expect(row("Grace"), findsOneWidget);
      expect(row("Founder"), findsOneWidget);
      expect(row("Lets one person in"), findsOneWidget);
      expect(row("Admin"), findsOneWidget);
      expect(row("Writer"), findsNWidgets(2));
      expect(row("Lets anyone ask to join"), findsOneWidget);
      expect(row("You decide"), findsOneWidget);
    });

    testWidgets("lies equally far from every edge of the sheet", (
      tester,
    ) async {
      await open(tester, members: [member("Ken")]);

      final sheet = tester.getRect(find.byType(InspectorScaffold));
      final page = tester.getRect(
        find
            .descendant(
              of: find.byType(PagePane),
              matching: find.byType(FocusHighlight),
            )
            .first,
      );
      expect([
        page.left - sheet.left,
        page.top - sheet.top,
        sheet.right - page.right,
        sheet.bottom - page.bottom,
      ], everyElement(8));
    });

    testWidgets("has no heading for what nobody is under", (tester) async {
      final panel = await open(tester, members: [member("Ken")]);

      expect(panel.headings, isNot(contains("Want to join")));
      expect(panel.headings, isNot(contains("Invite links")));
    });

    testWidgets("shows its own shape until it is all there", (tester) async {
      tester.reduceMotion();
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        membership(joinRequests: null),
      ], at: peoplePage());

      expect(panel.shows("Loading people"), isTrue);
    });

    testWidgets("tells that it did not load", (tester) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        membership(members: null, failure: ApiException.internalServerError()),
      ], at: peoplePage());

      expect(panel.shows("People did not load"), isTrue);
    });
  });

  group("someone who wants to join", () {
    testWidgets("is let in with the default role by one press", (tester) async {
      final panel = await open(tester, requests: [_grace]);
      await select(panel, ["Grace"]);

      await panel.tapOn(find.widgetWithText(Button, "Let in"));

      await panel.eventually(
        () => expect(panel.headings, isNot(contains("Want to join"))),
      );
      expect(row("Grace"), findsOneWidget);
      expect(row("Guest"), findsOneWidget);
      expect(inspector(tester).isOpen, isFalse);
    });

    testWidgets("gets the roles that were chosen, together with the others", (
      tester,
    ) async {
      final panel = await open(tester, requests: [_grace, _linus]);
      await select(panel, ["Grace", "Linus"]);
      expect(inspector(tester).texts, contains("2 people want to join"));

      await panel.tapOn(find.widgetWithText(ToggleChip, "Writer"));
      await panel.tapOn(find.widgetWithText(ToggleChip, "Guest"));
      // Nobody can be a member without a role.
      expect(chip(tester, "Writer").onChanged, isNull);
      await panel.tapOn(find.text("Let in (2)"));

      await panel.eventually(() => expect(row("Writer"), findsNWidgets(2)));
      expect(row("Guest"), findsNothing);
    });

    testWidgets("is offered the default role again after another was chosen "
        "for someone else", (tester) async {
      final panel = await open(tester, requests: [_grace, _linus]);
      await select(panel, ["Grace"]);
      await panel.tapOn(find.widgetWithText(ToggleChip, "Admin"));
      expect(chip(tester, "Admin").selected, isTrue);

      await select(panel, ["Linus"]);

      expect(chip(tester, "Admin").selected, isFalse);
      expect(chip(tester, "Guest").selected, isTrue);
    });

    testWidgets("is gone while the decline sends and selected again when it is "
        "refused", (tester) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        membershipBackend(roles: _roles, joinRequests: [_grace]),
      ], at: peoplePage());
      final reply = Completer<Uint8List>();
      panel.world.nats.registerHandler(
        "$_scope.join_requests.decline",
        (_) => reply.future,
      );
      await select(panel, ["Grace"]);

      await tester.hold(find.widgetWithText(Button, "Decline"));
      await panel.eventually(() => expect(row("Grace"), findsNothing));
      await panel.eventually(() => expect(inspector(tester).isOpen, isFalse));

      reply.complete(
        skir.DeclineOrganizationJoinRequestResponse.serializer.toBytes(
          skir.DeclineOrganizationJoinRequestResponse.createRequestNotFoundError(
            requestId: _grace.requestId,
          ),
        ),
      );
      await panel.eventually(() => expect(row("Grace"), findsOneWidget));
      await panel.settle();
      expect(inspector(tester).isOpen, isTrue);
      expect(find.textContaining("Could not decline Grace"), findsOneWidget);
    });

    testWidgets("leaves the list and the inspector when the time runs out", (
      tester,
    ) async {
      final panel = await open(
        tester,
        requests: [
          joinRequest(
            "late",
            name: "Late",
            requestedAt: clock.now(),
            expiresAt: clock.now().add(const Duration(seconds: 20)),
          ),
        ],
      );
      await panel.tapOn(row("Late"));
      expect(inspector(tester).isOpen, isTrue);

      await tester.pump(const Duration(seconds: 25));
      await panel.settle();

      expect(row("Late"), findsNothing);
      expect(inspector(tester).isOpen, isFalse);
    });
  });

  group("a member", () {
    testWidgets("gets and loses a role at once", (tester) async {
      final panel = await open(
        tester,
        members: [
          member("Ken", roles: [_writer]),
        ],
      );
      await select(panel, ["Ken"]);

      await panel.tapOn(find.widgetWithText(ToggleChip, "Admin"));
      await panel.eventually(() => expect(row("Admin"), findsOneWidget));
      await panel.tapOn(find.widgetWithText(ToggleChip, "Writer"));
      await panel.eventually(() => expect(row("Writer"), findsNothing));

      expect(chip(tester, "Admin").onChanged, isNull);
    });

    testWidgets("keeps a role that only the organization gives", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [
          member("Ken", roles: [_founder]),
        ],
      );
      await select(panel, ["Ken"]);

      expect(find.widgetWithText(ToggleChip, "Founder"), findsNothing);
      expect(
        inspector(tester).texts,
        contains("The founder cannot be removed."),
      );
      await panel.tapOn(find.widgetWithText(ToggleChip, "Admin"));

      await panel.eventually(() => expect(row("Admin"), findsOneWidget));
      expect(row("Founder"), findsOneWidget);
    });

    testWidgets("shares a change with the other selected members, who keep "
        "what differs", (tester) async {
      final panel = await open(
        tester,
        members: [
          member("Ken", roles: [_admin, _guest]),
          member("Radia", roles: [_writer, _guest]),
        ],
      );
      await select(panel, ["Ken", "Radia"]);
      expect(
        inspector(tester).texts,
        contains("A dash means only some of them have it."),
      );

      await panel.tapOn(find.widgetWithText(ToggleChip, "Admin"));

      await panel.eventually(() => expect(row("Admin"), findsNWidgets(2)));
      expect(row("Writer"), findsOneWidget);
      expect(chip(tester, "Admin").selected, isTrue);
      expect(chip(tester, "Writer").selected, isFalse);
    });

    testWidgets("is told about when a change of roles is refused", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        membershipService(
          roles: _roles,
          members: [
            member("Ken", roles: [_writer]),
          ],
          commandFailure: StateError("unreachable"),
        ),
      ], at: peoplePage());
      await select(panel, ["Ken"]);

      await panel.tapOn(find.widgetWithText(ToggleChip, "Admin"));

      await panel.eventually(
        () => expect(
          find.textContaining("The roles did not change"),
          findsOneWidget,
        ),
      );
      expect(row("Admin"), findsNothing);
    });
  });

  group("the founder", () {
    testWidgets("cannot be removed, alone or together with others", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [
          member("Ada", roles: [_founder]),
          member("Ken", roles: [_writer]),
        ],
      );
      final remove = find.widgetWithText(Button, "Remove");

      await select(panel, ["Ken"]);
      expect(remove, findsOneWidget);
      await select(panel, ["Ada"]);
      expect(remove, findsNothing);
      await select(panel, ["Ken", "Ada"]);
      expect(find.textContaining("Remove"), findsNothing);

      await tester.holdKey(LogicalKeyboardKey.delete);
      await panel.settle();
      expect(row("Ken"), findsOneWidget);
      expect(
        inspector(tester).texts,
        contains(
          "The founder cannot be removed. Leave them out to remove the "
          "others.",
        ),
      );
    });
  });

  group("after something is gone the keyboard", () {
    Future<void> expectStandsOn(PanelDriver panel, SelectableIdentifier id) =>
        panel.eventually(() {
          expect(SelectableScope.primaryFocusedId(), id);
          expect(panel.container.read(selectionProvider), isEmpty);
        });

    testWidgets("stands on the next row when that was done in the inspector", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [member("Ken"), member("Radia"), member("Hedy")],
      );
      await select(panel, ["Radia"]);
      final button = find.widgetWithText(Button, "Remove");
      Focus.of(
        tester.element(
          find.descendant(of: button, matching: find.text("Remove")),
        ),
      ).requestFocus();
      await panel.settle();

      await tester.holdKey(LogicalKeyboardKey.enter);

      await expectStandsOn(panel, MemberIdentifier(member("Hedy").userId));
    });

    testWidgets("stands on the row before when the last one is gone", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [member("Ken")],
        links: [joinCode("one"), joinCode("two", singleUse: false)],
      );
      await panel.tapOn(find.byKey(Key(joinCode("two").code.id)));

      await tester.holdKey(LogicalKeyboardKey.delete);

      await expectStandsOn(panel, InviteLinkIdentifier(joinCode("one").code));
    });

    testWidgets("stands beside them when several are gone", (tester) async {
      final panel = await open(
        tester,
        members: [
          member("Ken"),
          member("Radia"),
          member("Hedy"),
          member("Linus"),
        ],
      );
      await select(panel, ["Ken", "Radia", "Hedy"]);

      await tester.hold(find.text("Remove (3)"));

      await expectStandsOn(panel, MemberIdentifier(member("Linus").userId));
    });
  });

  testWidgets("the roles in the inspector are one stop, with Enter to go in", (
    tester,
  ) async {
    final panel = await open(
      tester,
      members: [
        member("Ken", roles: [_writer]),
      ],
    );
    await select(panel, ["Ken"]);
    bool inRoles() =>
        primaryFocus?.context?.findAncestorWidgetOfExactType<ToggleChip>() !=
        null;
    Focus.of(tester.element(find.text("Remove").first)).requestFocus();
    await panel.settle();

    await panel.press(LogicalKeyboardKey.arrowUp);
    expect(inRoles(), isFalse);
    await panel.press(LogicalKeyboardKey.enter);
    expect(inRoles(), isTrue);
  });

  group("an invite link", () {
    testWidgets("is copied whole while its code stays covered", (tester) async {
      final clipboard = tester.recordClipboard();
      final panel = await open(tester, links: [joinCode("abc123")]);
      await panel.tapOn(row("Lets one person ask to join"));

      await panel.tapOn(find.widgetWithText(Button, "Copy link"));

      expect(clipboard, ["${joinCodeUrlPrefix}abc123"]);
      expect(panel.reads("abc123"), isFalse);
      expect(panel.shows("Link copied"), isTrue);
    });

    testWidgets("tells who made it and how often it was used", (tester) async {
      final left = skir.recordId("user:left");
      await open(
        tester,
        members: [
          member("Ada"),
          member("Grace"),
          member("", id: "quiet"),
        ],
        links: [
          joinCode("one", createdBy: skir.recordId("user:ada")),
          joinCode(
            "two",
            singleUse: false,
            createdBy: skir.recordId("user:grace"),
            uses: 12,
          ),
          joinCode("three", singleUse: false, createdBy: left, uses: 1),
          joinCode("four"),
          joinCode("five", createdBy: skir.recordId("user:quiet")),
        ],
      );
      final words = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(InviteLinkFace),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data ?? "")
          .toList();

      expect(
        [
          for (final (index, word) in words.indexed)
            if (word.startsWith("Made by")) "$word${words[index + 1]}",
        ],
        [
          "Made by you, not used yet",
          "Made by Grace, used 12 times",
          "Made by someone who left, used once",
          "Made by a deleted account, not used yet",
          "Made by someone without a name, not used yet",
        ],
      );
    });

    testWidgets("keeps its number in sight behind a long name", (tester) async {
      final maker = member("Maximiliana Theodora Wilhelmina von Habsburg " * 3);
      await open(
        tester,
        members: [maker],
        links: [joinCode("one", createdBy: maker.userId, uses: 12)],
      );

      final line = tester.renderObject<RenderParagraph>(row(" used 12 times"));
      expect(line.didExceedMaxLines, isFalse);
    });

    testWidgets("folds its roles before it cuts who made it", (tester) async {
      final maker = member("Grace");
      final panel = await open(
        tester,
        members: [maker],
        links: [
          joinCode(
            "one",
            createdBy: maker.userId,
            roles: [for (final role in _roles) role.roleId],
          ),
        ],
        more: [window(const Size(1600, 900))],
      );
      final made = row("Made by Grace,");
      bool isWhole() =>
          !tester.renderObject<RenderParagraph>(made).didExceedMaxLines;
      debugPrint(
        "ROW ${tester.getSize(find.byType(InviteLinkFace))} ${tester.getSize(made)}",
      );
      expect(isWhole(), isTrue);
      expect(row("Guest").hitTestable(), findsOneWidget);

      await panel.tapOn(made);
      await panel.settle();

      expect(isWhole(), isTrue);
      expect(row("Founder").hitTestable(), findsOneWidget);
      expect(row("Guest").hitTestable(), findsNothing);
      expect(
        find.textContaining(RegExp(r"^\+\d$")).hitTestable(),
        findsOneWidget,
      );
    });

    testWidgets("shows a new use while the page is open", (tester) async {
      final grace = member("Grace");
      final link = joinCode("one", singleUse: false, createdBy: grace.userId);
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        membershipBackend(roles: _roles, members: [grace], joinCodes: [link]),
      ], at: peoplePage());
      await panel.tapOn(row("Lets anyone ask to join"));
      expect(panel.shows("Not yet"), isTrue);

      panel.world.nats.announceJoinCodes(
        acme.organizationId,
        skir.OrganizationJoinCodesChanged(
          sequence: 2,
          changes: [
            skir.OrganizationJoinCodesChange.wrapUpdate(
              joinCode(
                "one",
                singleUse: false,
                createdBy: grace.userId,
                uses: 2,
              ),
            ),
          ],
        ),
      );

      await panel.eventually(() {
        expect(row(" used 2 times"), findsOneWidget);
        expect(panel.shows("2 times"), isTrue);
      });
    });

    testWidgets("is gone while it is revoked and comes back when that is "
        "refused", (tester) async {
      final link = joinCode("abc123");
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        membershipBackend(roles: _roles, joinCodes: [link]),
      ], at: peoplePage());
      final reply = Completer<Uint8List>();
      panel.world.nats.registerHandler(
        "$_scope.join_codes.revoke",
        (_) => reply.future,
      );
      await panel.tapOn(row("Lets one person ask to join"));

      await tester.hold(find.widgetWithText(Button, "Revoke"));
      await panel.eventually(
        () => expect(row("Lets one person ask to join"), findsNothing),
      );

      reply.complete(
        skir.RevokeOrganizationJoinCodeResponse.serializer.toBytes(
          skir.RevokeOrganizationJoinCodeResponse.createCodeNotFoundError(
            codeId: link.code,
          ),
        ),
      );
      await panel.eventually(
        () => expect(row("Lets one person ask to join"), findsOneWidget),
      );
      await panel.settle();
    });
  });

  group("the keyboard and the menu", () {
    testWidgets("select a whole group, and only that", (tester) async {
      final panel = await open(
        tester,
        members: [
          member("Ken", roles: [_guest]),
        ],
        requests: [_grace, _linus],
      );
      await select(panel, ["Grace"]);

      await panel.pressPrimary(LogicalKeyboardKey.keyA);
      expect(panel.container.read(selectionProvider), [
        JoinRequestIdentifier(_grace.requestId),
        JoinRequestIdentifier(_linus.requestId),
      ]);

      await panel.press(LogicalKeyboardKey.escape);
      expect(panel.container.read(selectionProvider), isEmpty);
    });

    testWidgets("let someone in", (tester) async {
      final panel = await open(tester, requests: [_grace]);
      await select(panel, ["Grace"]);

      await panel.pressPrimary(LogicalKeyboardKey.enter);

      await panel.eventually(() => expect(row("Guest"), findsOneWidget));
    });

    testWidgets("remove a member once the key was held, not at a press", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [member("Ken"), member("Radia"), member("Hedy")],
      );
      await select(panel, ["Ken", "Radia"]);

      await panel.press(LogicalKeyboardKey.delete);
      expect(row("Ken"), findsOneWidget);

      await tester.holdKey(LogicalKeyboardKey.delete);
      await panel.eventually(() {
        expect(row("Ken"), findsNothing);
        expect(row("Radia"), findsNothing);
      });
      expect(row("Hedy"), findsOneWidget);
    });

    testWidgets("revoke a link once it was held in the action row", (
      tester,
    ) async {
      final panel = await open(tester, links: [joinCode("abc123")]);
      await select(panel, ["Lets one person ask to join"]);
      final revoke = find.descendant(
        of: find.byType(ActionRow),
        matching: find.text("Revoke"),
      );

      await tester.tap(revoke);
      await panel.settle();
      expect(row("Lets one person ask to join"), findsOneWidget);

      await tester.hold(revoke);
      await panel.eventually(
        () => expect(row("Lets one person ask to join"), findsNothing),
      );
    });

    testWidgets("offer for each kind what the inspector offers", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [member("Ken")],
        requests: [_grace],
        links: [joinCode("abc123")],
      );

      for (final (name, entries) in [
        ("Grace", ["Let in as Guest", "Decline"]),
        ("Ken", ["Remove"]),
        ("Lets one person ask to join", ["Copy link", "Revoke"]),
      ]) {
        await tester.tap(row(name), buttons: kSecondaryMouseButton);
        await panel.settle();
        expect(ContextMenuDriver(tester).entries, entries, reason: name);
        await panel.press(LogicalKeyboardKey.escape);
      }
    });

    testWidgets("offer nothing for a request and a member together", (
      tester,
    ) async {
      final panel = await open(
        tester,
        members: [
          member("Ken", roles: [_guest]),
        ],
        requests: [_grace],
      );
      await select(panel, ["Grace", "Ken"]);

      expect(inspector(tester).texts, containsAll(["Grace", "Ken"]));
      expect(find.text("Decline"), findsNothing);
      expect(find.text("Remove"), findsNothing);
    });
  });

  for (final (place, size) in const [
    ("a wide window", Size(1400, 900)),
    ("a tablet", Size(700, 900)),
    ("a phone", Size(390, 844)),
  ]) {
    testWidgets("email addresses stay covered in $place", (tester) async {
      const email = "grace@typewriter.test";
      final panel = await open(
        tester,
        members: [member("Ken", email: email)],
        requests: [_grace],
        more: [window(size)],
      );

      for (final name in ["Grace", "Ken"]) {
        await panel.tapOn(row(name));
        expect(inspector(tester).isOpen, isTrue);
        expect(panel.reads(email), isFalse, reason: name);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
