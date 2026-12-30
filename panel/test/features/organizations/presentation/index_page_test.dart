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
      () => expect(
        panel.shows(
          "You already wait for 5 answers. Take one back to ask somewhere else.",
        ),
        isTrue,
      ),
    );
    expect(semanticsButton("Join").isEnabled, isFalse);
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
      () => expect(panel.field("Invite link or code").exists, isTrue),
    );
    await panel.field("Invite link or code").type("k3y");
    await panel.activateWithScreenReader("Join", settle: false);
    await panel.eventually(() => expect(answers, hasLength(1)));

    await panel.router.replaceAll([OrganizationRoute(organizationId: "acme")]);
    await panel.eventually(() {
      expect(panel.path, "/organization/acme/services");
      expect(find.text("Join", skipOffstage: false), findsNothing);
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
      () => expect(panel.field("Invite link or code").exists, isTrue),
    );
    await panel
        .field("Invite link or code")
        .type("https://panel.typewritermc.com/join/k3y");
    await panel.tapOn(find.text("Join"));
    await panel.eventually(
      () => expect(panel.shows("You asked Globex"), isTrue),
    );

    service.answer(service.waiting.single, accepted: true);
    await panel.eventually(
      () => expect(panel.shows("You asked Globex"), isFalse),
    );
    await panel.press(LogicalKeyboardKey.digit1);

    await panel.eventually(
      () => expect(panel.path, startsWith("/organization/globex")),
    );
  });

  testWidgets("a request that could not be taken back is there again, and a "
      "notice tells why", (tester) async {
    final service = FakeUserService(joinRequests: [userJoinRequest("globex")])
      ..commandFailure = Exception("connection reset");
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(service),
    ], at: const PanelLocation.route(IndexRoute()));
    await panel.eventually(
      () => expect(panel.shows("You asked Globex"), isTrue),
    );

    final button = tester.widget<Button>(
      find.byWidgetPredicate(
        (it) => it is Button && it.label == "Take back your request",
      ),
    );
    Object? failure;
    unawaited(
      Future.sync(button.onPressed!)
          .then<void>((_) {}, onError: (Object error) => failure = error),
    );
    await panel.eventually(() => expect(failure, isA<ToldFailure>()));
    await panel.settle();

    final container = panel.world.container;
    expect(panel.shows("You asked Globex"), isTrue);
    expect(
      container.read(noticesProvider).single.message,
      "No answer came. Globex may still have your request.",
    );
    expect(container.read(localWorkProvider).submissions, isEmpty);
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
    await panel.press(LogicalKeyboardKey.keyJ);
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

  group("during the closed beta", () {
    Future<PanelDriver> pumpWaiting(WidgetTester tester) => tester.pumpPanel([
      signedIn(ada),
      userService(FakeUserService(organizations: [organization("acme")])),
      organizationCreation(allowed: false),
    ], at: const PanelLocation.route(IndexRoute()));

    testWidgets("somebody without access is told so and cannot create", (
      tester,
    ) async {
      final panel = await pumpWaiting(tester);
      await panel.eventually(
        () => expect(panel.shows("Creating is not open for you yet"), isTrue),
      );

      await panel.press(LogicalKeyboardKey.keyN);

      expect(panel.field("Name").exists, isFalse);
    });

    testWidgets("the moment it opens is celebrated and leads to creating", (
      tester,
    ) async {
      final panel = await pumpWaiting(tester);
      await panel.eventually(
        () => expect(panel.shows("Creating is not open for you yet"), isTrue),
      );

      panel.container.read(creationAccessProvider.notifier).allow();
      await panel.eventually(
        () => expect(panel.shows("It is your turn"), isTrue),
      );
      await panel.tapOn(find.text("Start your own"));

      await panel.eventually(() {
        expect(panel.shows("It is your turn"), isFalse);
        expect(panel.field("Name").exists, isTrue);
      });
    });

    testWidgets("it waits until somebody is done typing", (tester) async {
      final panel = await pumpWaiting(tester);
      await panel.eventually(
        () => expect(panel.field("Invite link or code").exists, isTrue),
      );
      await panel.field("Invite link or code").type("k3y");

      panel.container.read(creationAccessProvider.notifier).allow();
      await panel.settle();
      expect(panel.shows("It is your turn"), isFalse);

      await panel.press(LogicalKeyboardKey.escape);
      await panel.eventually(
        () => expect(panel.shows("It is your turn"), isTrue),
      );
    });
  });

  test("the greeting follows the clock", () {
    expect(greetingAt(DateTime(2026, 1, 1, 9)), startsWith("Good morning"));
    expect(greetingAt(DateTime(2026, 1, 1, 21)), startsWith("Good evening"));
    expect(greetingAt(DateTime(2026, 1, 1, 3)), startsWith("Still up"));
  });
}
