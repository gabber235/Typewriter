import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _founder = role("founder", name: "Founder", assignable: false);
final _guest = role("guest", name: "Guest", defaultRole: true);
final _ada = member("Ada", roles: [_founder]);
final _grace = member("Grace", roles: [_guest]);

const _away = NatsClientException(
  kind: NatsFailureKind.unavailable,
  message: "The test took the server away",
);
const _noAnswer =
    "The server did not answer. Check your connection and try again.";

void main() {
  late FakeUserService service;
  late FakeMembershipService membership;

  Future<PanelDriver> open(
    WidgetTester tester, {
    skir.Organization? organization,
    List<skir.OrganizationMember>? members,
    List<skir.Organization> others = const [],
    Set<String> taken = const {},
    Duration answersAfter = Duration.zero,
    OwnPictures? pictures,
  }) {
    final open = organization ?? acme;
    membership = FakeMembershipService(
      roles: [_founder, _guest],
      members: members ?? [_ada, _grace],
      joinCodes: [joinCode("one")],
    );
    service = FakeUserService(
      organizations: [open, ...others],
      nameTaken: taken.contains,
      membership: membership,
    );
    return tester.pumpPanel([
      signedIn(ada, organization: open, others: others),
      membershipOf(membership),
      userService(service, services: FakeServicesService()),
      latency(answersAfter),
      if (pictures != null) ownPicturesFrom(pictures),
    ], at: organizationSettings());
  }

  Finder button(String label) => find.widgetWithText(Button, label);

  Future<void> rename(PanelDriver panel, String name) async {
    await panel.tester.enterText(find.byType(EditorTextField).first, name);
    await panel.settle();
  }

  testWidgets("tells the numbers of the organization", (tester) async {
    final panel = await open(
      tester,
      members: [
        _ada,
        _grace,
        member("Kai", roles: [_guest], joinedAt: clock.now()),
      ],
    );

    await panel.eventually(() => expect(panel.shows("3 people"), isTrue));
    expect(panel.shows("1 joined lately"), isTrue);
    expect(find.bySemanticsLabel("No services."), findsOneWidget);
    expect(
      find.bySemanticsLabel("1 invite link. No uses yet."),
      findsOneWidget,
    );
  });

  group("who gets in", () {
    testWidgets("the founder finds the settings in the sidebar", (
      tester,
    ) async {
      final panel = await open(tester);

      await panel.eventually(
        () => expect(find.byType(OrganizationLook), findsOneWidget),
      );
      expect(find.widgetWithText(SidebarLink, "Settings"), findsOneWidget);
    });

    testWidgets("anyone else is sent to the people and told why", (
      tester,
    ) async {
      final panel = await open(
        tester,
        organization: organization("Acme", founder: grace),
      );

      await panel.eventually(
        () => expect(panel.path, "/organization/acme/people"),
      );
      expect(
        panel.shows(
          "Only the founder can open the settings of this organization.",
        ),
        isTrue,
      );
      expect(find.widgetWithText(SidebarLink, "Settings"), findsNothing);
    });

    testWidgets("somebody who is made the founder is told once", (
      tester,
    ) async {
      final panel = await open(
        tester,
        organization: organization("Acme", founder: grace),
      );
      await panel.eventually(
        () => expect(panel.path, "/organization/acme/people"),
      );

      service.become(service.organizations.single.foundedBy(_ada.userId));

      await panel.eventually(
        () => expect(
          panel.shows(
            "You are the founder of Acme now. Its settings are in the "
            "sidebar.",
          ),
          isTrue,
        ),
      );
      expect(find.widgetWithText(SidebarLink, "Settings"), findsOneWidget);
      expect(panel.world.container.read(founderNewsProvider), isEmpty);
    });
  });

  group("name and picture", () {
    testWidgets("nobody else sees a new name until it is applied", (
      tester,
    ) async {
      final panel = await open(tester);
      await rename(panel, "globex");
      expect(service.organizations.single.name, "Acme");

      await panel.tapOn(button("Apply"));

      await panel.eventually(
        () => expect(service.organizations.single.name, "globex"),
      );
    });

    testWidgets("a taken name is told at the name and can be changed", (
      tester,
    ) async {
      final panel = await open(tester, taken: {"globex"});
      await rename(panel, "globex");
      await panel.tapOn(button("Apply"));
      await panel.eventually(
        () => expect(
          panel.shows(
            "Another organization is called Globex. Choose another name.",
          ),
          isTrue,
        ),
      );
      expect(service.organizations.single.name, "Acme");

      await rename(panel, "initech");
      await panel.tapOn(button("Apply"));

      await panel.eventually(
        () => expect(service.organizations.single.name, "initech"),
      );
    });

    testWidgets("an apply that fails is told once, at the button", (
      tester,
    ) async {
      final panel = await open(tester);
      await rename(panel, "globex");
      service.commandFailure = _away;

      await panel.tapOn(button("Apply"));

      await panel.eventually(
        () => expect(find.text(_noAnswer), findsOneWidget),
      );
      await panel.settle();
      expect(panel.world.container.read(noticesProvider), isEmpty);
      final work = panel.world.container.read(localWorkProvider);
      expect(work.entries.values.where((entry) => entry.needsCare), isEmpty);
      expect(work.submissionsNeedingCare, isEmpty);
      expect(tester.widget<Button>(button("Apply")).onPressed, isNotNull);
    });

    testWidgets("an apply that fails after leaving the page is a notice", (
      tester,
    ) async {
      final panel = await open(
        tester,
        answersAfter: const Duration(seconds: 5),
      );
      await rename(panel, "globex");
      // The answer is still on its way, so nothing may wait for it here.
      await tester.tap(button("Apply"));
      await tester.pump(kDoubleTapTimeout);
      await tester.tap(find.widgetWithText(SidebarLink, "People"));
      await panel.eventually(
        () => expect(find.byType(OrganizationSettingsPage), findsNothing),
      );

      service.commandFailure = _away;
      await tester.pump(const Duration(seconds: 5));

      await panel.eventually(
        () => expect(find.text(_noAnswer), findsOneWidget),
      );
      expect(panel.world.container.read(noticesProvider), hasLength(1));
    });

    testWidgets("another organization opens after a question while something "
        "is not applied", (tester) async {
      const question = "Leave this work session?";
      final globex = organization("Globex");
      final panel = await open(tester, others: [globex]);
      Future<void> leave() async {
        unawaited(
          panel.router.navigate(OrganizationRoute(organizationId: "globex")),
        );
        await panel.settle();
      }

      await rename(panel, "initech");
      await leave();
      await panel.dialog.choose("Stay", message: question);
      expect(panel.path, "/organization/acme/settings");
      expect(panel.shows("Only you see this so far"), isTrue);
      expect(find.text("initech"), findsWidgets);

      await panel.tapOn(button("Discard"));
      await leave();
      expect(panel.dialog.showing(question), isFalse);
      expect(panel.path, startsWith("/organization/globex"));
    });

    testWidgets("signing out asks while something is not applied", (
      tester,
    ) async {
      const question = "Leave this work session?";
      final panel = await open(tester);
      await rename(panel, "initech");

      await panel.tapOn(find.byType(UserMenu));
      await tester.hold(find.text("Sign out"), weight: .light);
      await panel.eventually(
        () => expect(panel.dialog.showing(question), isTrue),
      );
      await panel.dialog.choose("Leave", message: question);

      await panel.eventually(() => expect(panel.world.session.user, isNull));
    });

    testWidgets("a draft of somebody who is no longer the founder holds nobody "
        "back", (tester) async {
      final panel = await open(tester);
      await rename(panel, "initech");
      final work = panel.watch(localWorkProvider);
      await panel.eventually(
        () => expect(work.read().blocksNavigation, isTrue),
      );

      service.become(service.organizations.single.foundedBy(_grace.userId));

      await panel.eventually(
        () => expect(work.read().blocksNavigation, isFalse),
      );
    });

    testWidgets("discarding brings the name back", (tester) async {
      final panel = await open(tester);
      await rename(panel, "globex");

      await panel.tapOn(button("Discard"));

      await panel.eventually(() => expect(panel.shows("Acme"), isTrue));
      expect(panel.shows("Globex"), isFalse);
    });

    testWidgets("another drawn picture goes with the same apply", (
      tester,
    ) async {
      final panel = await open(tester);

      // Pictures are read outside of the time of a test.
      await tester.runAsync(() async {
        await tester.tap(button("Draw another"));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await panel.eventually(
        () => expect(
          tester
              .widget<OrganizationLook>(find.byType(OrganizationLook))
              .picture
              .address,
          isNotEmpty,
        ),
      );
      expect(service.organizations.single.logoUrl, isEmpty);
      await panel.settle();
      await panel.tapOn(button("Apply"));

      await panel.eventually(
        () => expect(service.organizations.single.logoUrl, isNotEmpty),
      );
    });
  });

  testWidgets("a picture that is changed elsewhere shows at once", (
    tester,
  ) async {
    final panel = await open(tester);
    const next = "https://api.dicebear.com/elsewhere";

    final now = service.organizations.single;
    service.become(
      skir.Organization(
        organizationId: now.organizationId,
        name: now.name,
        logoUrl: next,
        founderId: now.founderId,
        createdAt: now.createdAt,
        revision: now.revision + 1,
      ),
    );

    await panel.eventually(
      () => expect(
        tester
            .widget<OrganizationLook>(find.byType(OrganizationLook))
            .picture
            .address,
        next,
      ),
    );
    final container = panel.world.container;
    expect(container.read(organizationDraftingProvider).picture, isFalse);
  });

  group("a picture of their own", () {
    /// The engine reads and draws pictures outside of the test's time.
    Future<void> until(WidgetTester tester, bool Function() happened) async {
      for (var turn = 0; turn < 100 && !happened(); turn++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(happened(), isTrue);
    }

    testWidgets("is only sent with Apply, waits while they look at another "
        "page, and stays once it is saved", (tester) async {
      final pictures = FakeOwnPictures("logo.png", onePixelPng);
      final panel = await open(tester, pictures: pictures);
      await tester.tap(button("Choose a picture"));
      await until(tester, () => panel.shows("Remove yours"));
      await panel.settle();
      await panel.tapOn(find.widgetWithText(SidebarLink, "People"));
      await panel.eventually(
        () => expect(find.byType(OrganizationSettingsPage), findsNothing),
      );
      await panel.tapOn(find.widgetWithText(SidebarLink, "Settings"));
      await panel.eventually(() => expect(panel.shows("Remove yours"), isTrue));
      expect(pictures.stored, 0);

      await tester.tap(button("Apply"));
      await until(
        tester,
        () => service.organizations.single.logoUrl == pictures.address,
      );
      await panel.settle();

      expect(pictures.stored, 1);
      expect(panel.shows("Remove yours"), isTrue);
      final container = panel.world.container;
      expect(container.read(organizationDraftingProvider).picture, isFalse);
    });

    testWidgets("that does not upload is told at Apply and nothing changes", (
      tester,
    ) async {
      final pictures = FakeOwnPictures("logo.png", onePixelPng)..failures = 1;
      final panel = await open(tester, pictures: pictures);
      await tester.tap(button("Choose a picture"));
      await until(tester, () => panel.shows("Remove yours"));
      await panel.settle();

      await tester.tap(button("Apply"));
      await until(
        tester,
        () => panel.shows(
          "Your picture did not upload. Try again, or remove it.",
        ),
      );
      await panel.settle();

      expect(service.organizations.single.logoUrl, isEmpty);
      expect(panel.shows("Remove yours"), isTrue);
    });
  });

  group("handing over", () {
    Future<PanelDriver> choose(WidgetTester tester, String name) async {
      final panel = await open(tester);
      await tester.ensureVisible(button("Hand over"));
      await panel.settle();
      await panel.tapOn(button("Hand over"));
      await panel.settle();
      await panel.tapOn(find.byType(Dropdown<skir.RecordId>));
      await panel.settle();
      await panel.tapOn(find.text(name).last);
      await panel.settle();
      return panel;
    }

    testWidgets("holding the button makes the chosen member the founder", (
      tester,
    ) async {
      final panel = await choose(tester, "Grace");

      await tester.hold(button("Hand over").last);

      await panel.eventually(
        () => expect(panel.shows("Grace is the founder now"), isTrue),
      );
      expect(service.organizations.single.founderId, _grace.userId);
      expect(find.widgetWithText(SidebarLink, "Settings"), findsNothing);
    });

    testWidgets("a member who left meanwhile is told at the choice", (
      tester,
    ) async {
      final panel = await choose(tester, "Grace");

      membership.removed(_grace.userId);

      await panel.eventually(
        () => expect(
          panel.shows("Grace is no longer a member. Choose someone else."),
          isTrue,
        ),
      );
      expect(service.organizations.single.founderId, _ada.userId);
    });

    testWidgets("somebody alone is led to inviting a person first", (
      tester,
    ) async {
      final panel = await open(tester, members: [_ada]);
      await panel.eventually(() => expect(button("Invite"), findsOneWidget));

      await tester.ensureVisible(button("Invite"));
      await panel.settle();
      await panel.tapOn(button("Invite"));

      await panel.eventually(
        () => expect(panel.path, "/organization/acme/people"),
      );
    });
  });

  group("deleting", () {
    testWidgets("asks for the name, says goodbye and goes to the "
        "organizations", (tester) async {
      final panel = await open(tester);
      await tester.ensureVisible(button("Delete"));
      await panel.settle();
      await panel.tapOn(button("Delete"));
      await panel.settle();
      expect(panel.shows("You and 1 other person lose access."), isTrue);
      expect(tester.widget<Button>(button("Delete").last).onPressed, isNull);

      await tester.enterText(find.byType(EditorTextField).last, "acme");
      await panel.settle();
      await tester.hold(button("Delete").last, weight: HoldWeight.permanent);

      await panel.eventually(
        () => expect(panel.shows("Goodbye, Acme"), isTrue),
      );
      expect(service.organizations, isEmpty);
      expect(panel.path, "/");
      expect(
        panel.shows("You no longer have access to this organization."),
        isFalse,
      );
    });
  });
}
