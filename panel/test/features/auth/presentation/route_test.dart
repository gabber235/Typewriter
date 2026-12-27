import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the character shows how signing in goes", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.route(AuthRoute()),
    );
    TypewriterAct doing() => tester
        .widget<TypewriterCharacter>(find.byType(TypewriterCharacter))
        .doing;
    expect(doing(), TypewriterAct.idle);

    var provider = Completer<void>();
    panel.world.session.onSignIn = () => provider.future;
    await tester.tap(find.text("Sign in"));
    await panel.eventually(() => expect(doing(), TypewriterAct.loading));

    provider.completeError(Exception("The window was closed"));
    await panel.eventually(() => expect(doing(), TypewriterAct.failed));

    provider = Completer();
    await panel.settle();
    await tester.tap(panel.labeled("Sign in"));
    await panel.eventually(() => expect(doing(), TypewriterAct.loading));
    provider.complete();
    await panel.eventually(() => expect(doing(), TypewriterAct.succeeded));
    await panel.settle();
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
