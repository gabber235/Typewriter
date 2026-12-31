import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the character shows how signing in goes", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.route(AuthRoute()),
      motion: true,
    );
    TypewriterAct doing() => tester
        .widget<TypewriterCharacter>(find.byType(TypewriterCharacter))
        .doing;
    expect(doing(), TypewriterAct.greeting);

    var provider = Completer<void>();
    panel.world.session.onSignIn = () => provider.future;
    await tester.tap(find.text("Sign in"));
    await panel.eventually(() => expect(doing(), TypewriterAct.loading));

    provider.completeError(Exception("The window was closed"));
    await panel.eventually(() => expect(doing(), TypewriterAct.failed));
    await panel.eventually(
      () => expect(
        find.text("Could not sign in. Please try again."),
        findsOneWidget,
      ),
    );

    provider = Completer();
    await panel.settle();
    await tester.tap(panel.labeled("Sign in"));
    await panel.eventually(() => expect(doing(), TypewriterAct.loading));
    provider.complete();
    await panel.eventually(() => expect(doing(), TypewriterAct.succeeded));
    await panel.settle();
  });

  testWidgets("closing the window of the provider goes back to the story", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.route(AuthRoute()),
    );
    TypewriterAct? doing() =>
        tester.widget<StoryStage>(find.byType(StoryStage)).doing;
    final window = Completer<void>();
    panel.world.session
      ..closesSignIn = true
      ..onSignIn = () => window.future;
    await tester.tap(find.text("Sign in"));
    await panel.eventually(() => expect(doing(), TypewriterAct.loading));

    window.complete();
    await panel.eventually(() => expect(doing(), isNull));
    await panel.settle();
    expect(find.text("Could not sign in. Please try again."), findsNothing);
  });

  testWidgets("the main action key signs in", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.route(AuthRoute()),
    );
    var asked = 0;
    panel.world.session.onSignIn = () async => asked++;
    await panel.pressPrimary(LogicalKeyboardKey.enter);
    await panel.eventually(() => expect(asked, 1));
  });

  testWidgets("somebody who signs out is told goodbye", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada, organization: acme)]);
    await panel.container.read(authProvider.notifier).signOut();
    await panel.eventually(
      () => expect(
        find.byWidgetPredicate(
          (it) =>
              it is TypewriterCharacter &&
              it.doing == TypewriterAct.sayingGoodbye,
        ),
        findsOneWidget,
      ),
    );
    await panel.settle();
  });

  testWidgets("large text leaves room for the button", (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const size = Size(390, 844);
    await tester.pumpPanel([
      window(size),
    ], at: const PanelLocation.route(AuthRoute()));
    final button = tester.getRect(find.widgetWithText(Button, "Sign in"));
    expect(button.intersect(Offset.zero & size), button);
    expect(tester.getSize(find.byType(TypewriterCharacter)).height, isPositive);
  });

  for (final size in const [Size(1400, 900), Size(390, 844), Size(700, 360)]) {
    testWidgets("signing in fits a window of $size", (tester) async {
      await tester.pumpPanel([
        window(size),
      ], at: const PanelLocation.route(AuthRoute()));

      final page = Offset.zero & size;
      for (final part in [
        find.byType(TypewriterCharacter),
        find.widgetWithText(Button, "Sign in"),
      ]) {
        final place = tester.getRect(part);
        expect(place.intersect(page), place);
      }
      expect(
        tester.getSize(find.byType(TypewriterCharacter)).height,
        greaterThan(80),
      );
    });
  }
}
