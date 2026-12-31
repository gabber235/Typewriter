import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<PanelDriver> openInvite(
    WidgetTester tester,
    FakeUserService service, {
    bool motion = false,
  }) async {
    final panel = await tester.pumpPanel(
      [signedIn(ada), userService(service)],
      at: PanelLocation.route(InviteRoute(code: "k3y")),
      motion: motion,
    );
    await panel.eventually(
      () => expect(panel.shows("You are invited"), isTrue),
    );
    return panel;
  }

  testWidgets("opening an invite asks nothing until a person accepts it", (
    tester,
  ) async {
    final service = FakeUserService(invited: (_) => organization("globex"));
    final panel = await openInvite(tester, service);
    await panel.settle();
    expect(service.waiting, isEmpty);

    await panel.tapOn(find.text("Accept the invite"));

    await panel.eventually(
      () => expect(panel.shows("Globex has your request"), isTrue),
    );
    expect(service.waiting, hasLength(1));
  });

  testWidgets("a yes while the page is open lets the person in", (
    tester,
  ) async {
    final service = FakeUserService(invited: (_) => organization("globex"));
    final panel = await openInvite(tester, service);
    await panel.tapOn(find.text("Accept the invite"));
    await panel.eventually(() => expect(service.waiting, hasLength(1)));

    service.answer(service.waiting.single, accepted: true);
    await panel.eventually(() => expect(find.text("Go to Globex"), findsOne));
    expect(panel.shows("Welcome to Globex"), isTrue);
    await panel.tapOn(find.text("Go to Globex"));

    await panel.eventually(
      () => expect(panel.path, startsWith("/organization/globex")),
    );
  });

  testWidgets("a yes also comes in for who asked before", (tester) async {
    final service = FakeUserService(invited: (_) => organization("globex"));
    final panel = await openInvite(tester, service);
    await panel.tapOn(find.text("Accept the invite"));
    await panel.eventually(() => expect(service.waiting, hasLength(1)));
    // The same person opens another invite of the same organization.
    unawaited(
      panel.container
          .read(appRouterProvider)
          .navigate(InviteRoute(code: "other")),
    );
    await panel.eventually(
      () => expect(find.text("Accept the invite"), findsOne),
    );
    await panel.tapOn(find.text("Accept the invite"));
    await panel.eventually(
      () => expect(panel.shows("Globex still has your request"), isTrue),
    );

    service.answer(service.waiting.single, accepted: true);
    await panel.eventually(() => expect(find.text("Go to Globex"), findsOne));
    expect(panel.shows("Welcome to Globex"), isTrue);
  });

  testWidgets("an invite that lets everybody in does so at once", (
    tester,
  ) async {
    final panel = await openInvite(
      tester,
      FakeUserService(
        invited: (_) => organization("globex"),
        letsIn: (_) => true,
      ),
    );

    await panel.tapOn(find.text("Accept the invite"));

    await panel.eventually(
      () => expect(panel.shows("Welcome to Globex"), isTrue),
    );
  });

  testWidgets("an invite that no longer works leads back to the "
      "organizations", (tester) async {
    final panel = await openInvite(tester, FakeUserService());
    await panel.tapOn(find.text("Accept the invite"));
    await panel.eventually(
      () => expect(find.text("Your organizations"), findsOne),
    );
    expect(panel.shows("This invite no longer works"), isTrue);

    await panel.tapOn(find.text("Your organizations"));

    await panel.eventually(() => expect(panel.path, "/"));
  });

  testWidgets("the button never offers the next thing below the old words", (
    tester,
  ) async {
    final panel = await openInvite(
      tester,
      FakeUserService(
        invited: (_) => organization("globex"),
        letsIn: (_) => true,
      ),
      motion: true,
    );
    await panel.settle();
    const old = "Some teams let you in at once. Others answer you first.";
    Finder button() => find.byType(Button).last;
    final place = tester.getCenter(button());

    await tester.tap(find.text("Accept the invite"));
    for (var frame = 0; frame < 200; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (tester.widget<Button>(button()).label == "Go to Globex") {
        expect(panel.shows(old), isFalse, reason: "frame $frame");
      }
      expect(tester.getCenter(button()), place, reason: "frame $frame");
    }

    expect(panel.shows("Go to Globex"), isTrue);
  });

  testWidgets("an invite that ran out is told on the page and nowhere else", (
    tester,
  ) async {
    final panel = await openInvite(
      tester,
      FakeUserService(invited: (_) => null),
    );

    await panel.tapOn(find.text("Accept the invite"));
    await panel.eventually(
      () => expect(panel.shows("This invite no longer works"), isTrue),
    );
    await panel.settle();

    final container = panel.world.container;
    expect(container.read(localWorkProvider).submissions, isEmpty);
    expect(container.read(noticesProvider), isEmpty);
  });

  testWidgets("another link on the same page is another invite", (
    tester,
  ) async {
    final panel = await openInvite(
      tester,
      FakeUserService(
        invited: (code) => code == "k3y" ? null : organization("globex"),
      ),
    );
    await panel.tapOn(find.text("Accept the invite"));
    await panel.eventually(
      () => expect(panel.shows("This invite no longer works"), isTrue),
    );

    unawaited(
      panel.world.container
          .read(appRouterProvider)
          .navigate(InviteRoute(code: "0ther")),
    );
    await panel.eventually(
      () => expect(find.text("Accept the invite"), findsOne),
    );
    await panel.tapOn(find.text("Accept the invite"));

    await panel.eventually(
      () => expect(panel.shows("Globex has your request"), isTrue),
    );
  });

  testWidgets("somebody who is not signed in sees the invite and can sign in", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.route(InviteRoute(code: "k3y")),
    );

    await panel.eventually(
      () => expect(panel.shows("You are invited"), isTrue),
    );
    expect(panel.path, "/join/k3y");
    expect(panel.shows("Sign in"), isTrue);
    expect(panel.shows("Accept the invite"), isFalse);
  });
}
