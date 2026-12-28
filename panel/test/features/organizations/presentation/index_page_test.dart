import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final submit = skir.SubmitUserJoinRequestRequest(
    code: skir.recordId("organization_join_code:any"),
  ).operation(userId: ada.id).subject;

  testWidgets("a user waiting on five organizations cannot ask to join "
      "another", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userBackend(
        joinRequests: [
          for (final name in "abcde".split("")) userJoinRequest(name),
        ],
      ),
    ]);

    await panel.eventually(
      () => expect(panel.shows("Join with a link"), isTrue),
    );
    await panel.tapOn(find.text("Join with a link"));

    expect(
      panel.shows(
        "You already wait for 5 answers. Take one back to ask somewhere else.",
      ),
      isTrue,
    );
    expect(semanticsButton("Ask to join").isEnabled, isFalse);
  });

  testWidgets("a join request answered after its screen closed still lands "
      "and breaks nothing", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, others: [organization("acme")]),
      userBackend(),
    ], at: const PanelLocation.route(IndexRoute()));
    final answers = panel.world.nats.holdRequests(submit);
    // The request outlives the screen, as it does when the reply arrives
    // before the providers the screen used are disposed.
    final requests = panel.watch(userJoinRequestsProvider);
    await panel.eventually(
      () => expect(panel.shows("Join with a link"), isTrue),
    );
    await panel.tapOn(find.text("Join with a link"));
    await panel.field("Invite link or code").type("k3y");
    await panel.activateWithScreenReader("Ask to join", settle: false);
    await panel.eventually(() => expect(answers, hasLength(1)));

    await panel.router.replaceAll([OrganizationRoute(organizationId: "acme")]);
    await panel.eventually(() {
      expect(panel.path, "/organization/acme/services");
      expect(find.text("Ask to join", skipOffstage: false), findsNothing);
    });
    final made = userJoinRequest("acme");
    answers.single.complete(
      skir.SubmitUserJoinRequestResponse.serializer.toBytes(
        skir.SubmitUserJoinRequestResponse.createRequestMade(
          request: made,
          event: skir.UserJoinRequestsChanged(
            sequence: 2,
            changes: [skir.UserJoinRequestsChange.wrapAdd(made)],
          ),
        ),
      ),
    );
    await panel.settle();

    expect(requests.read().value, [made]);
    expect(tester.takeException(), isNull);
  });

  final invites = {
    "k3y": "k3y",
    "  k3y\n": "k3y",
    "https://panel.typewritermc.com/join/k3y": "k3y",
    "panel.typewritermc.com/join/k3y/": "k3y",
    "https://panel.typewritermc.com/join/k3y?from=mail": "k3y",
    "": null,
    "https://panel.typewritermc.com/join/": null,
    "https://typewritermc.com/docs": null,
    "come join us": null,
  };
  for (final MapEntry(key: pasted, value: code) in invites.entries) {
    test("pasting \"$pasted\" gives ${code ?? "no invite"}", () {
      expect(joinCodeIn(pasted), code);
    });
  }

  testWidgets("a request that is accepted becomes an organization to open", (
    tester,
  ) async {
    final service = FakeUserService(invited: (_) => organization("globex"));
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(service),
    ], at: const PanelLocation.route(IndexRoute()));
    await panel.eventually(
      () => expect(panel.shows("Join with a link"), isTrue),
    );
    await panel.tapOn(find.text("Join with a link"));
    await panel
        .field("Invite link or code")
        .type("https://panel.typewritermc.com/join/k3y");
    await panel.tapOn(find.text("Ask to join"));
    await panel.eventually(
      () => expect(panel.shows("Waiting for an answer"), isTrue),
    );

    service.answer(service.waiting.single, accepted: true);
    await panel.eventually(
      () => expect(panel.shows("Waiting for an answer"), isFalse),
    );
    await panel.press(LogicalKeyboardKey.digit1);

    await panel.eventually(
      () => expect(panel.path, startsWith("/organization/globex")),
    );
  });

  testWidgets("the arrows and Enter open an organization", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(
        FakeUserService(
          organizations: [organization("acme"), organization("globex")],
        ),
      ),
    ], at: const PanelLocation.route(IndexRoute()));
    await panel.eventually(() => expect(panel.shows("Globex"), isTrue));

    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.keyL);
    await panel.press(LogicalKeyboardKey.enter);

    await panel.eventually(
      () => expect(panel.path, startsWith("/organization/globex")),
    );
  });

  testWidgets("a number typed to find an organization opens none", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(
        FakeUserService(
          organizations: [
            for (var number = 1; number < 12; number++)
              organization("server $number"),
          ],
        ),
      ),
    ], at: const PanelLocation.route(IndexRoute()));
    await panel.eventually(
      () => expect(panel.field("Find an organization").exists, isTrue),
    );

    await panel.field("Find an organization").type("1");
    await panel.press(LogicalKeyboardKey.digit1);

    expect(panel.path, isNot(contains("organization")));
    expect(panel.shows("Server 2"), isFalse);
    expect(panel.shows("Server 11"), isTrue);
  });

  test("the greeting follows the clock", () {
    expect(greetingAt(DateTime(2026, 1, 1, 9)), startsWith("Good morning"));
    expect(greetingAt(DateTime(2026, 1, 1, 21)), startsWith("Good evening"));
    expect(greetingAt(DateTime(2026, 1, 1, 3)), startsWith("Still up"));
  });
}
