import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final outcome in ProviderLogoutOutcome.values) {
    testWidgets("Logout signs out locally when ending the provider session "
        "${outcome.name}", (tester) async {
      final panel = await tester.pumpPanel([signedIn(ada)]);
      final provider = panel.world.session.providerLogout..outcome = outcome;

      await panel.tapOn(find.byType(UserMenu));
      await tester.hold(find.text("Sign out"), weight: .light);
      await tester.pump();

      await panel.eventually(() => expect(find.text("Sign in"), findsWidgets));
      expect(panel.world.session.user, isNull);
      expect(panel.container.read(isAuthenticatedProvider).value, isFalse);
      expect(provider.attempts, 1);
      expect(
        tester.takeException(),
        outcome == ProviderLogoutOutcome.fails
            ? same(provider.failure)
            : isNull,
      );
    });
  }

  testWidgets("Logout asks before it loses unsaved work", (tester) async {
    const question = "Leave this work session?";
    final panel = await tester.pumpPanel([signedIn(ada)]);
    panel.container.read(localWorkProvider.notifier).register(UnsavedWork());
    Future<void> signOut() async {
      await panel.tapOn(find.byType(UserMenu));
      await tester.hold(find.text("Sign out"), weight: .light);
      await panel.eventually(
        () => expect(panel.dialog.showing(question), isTrue),
      );
    }

    await signOut();
    await panel.dialog.choose("Stay", message: question);
    expect(panel.world.session.user, ada);

    await signOut();
    await panel.dialog.choose("Leave", message: question);
    await panel.eventually(() => expect(panel.world.session.user, isNull));
  });

  testWidgets("UserMenu surfaces one sign out failure", (tester) async {
    final failure = StateError("sign out failed");
    final panel = await tester.pumpPanel([
      signedIn(ada),
    ], at: PanelLocation.component(const UserMenu()));
    panel.world.session.signOutFailure = failure;

    await panel.tapOn(find.text(ada.name));
    await tester.hold(find.text("Sign out"), weight: .light);
    await tester.pump();

    expect(find.text("Could not sign out. Please try again."), findsOneWidget);
    expect(tester.takeException(), same(failure));
    expect(panel.world.session.user, ada);
  });
}
