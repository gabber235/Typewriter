import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a startup failure shows its error centered in the window", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.telemetry),
    ], at: const PanelLocation.component(Text("Startup ready")));

    final middle = panel.world.window.width / 2;
    expect(
      tester.getCenter(find.text(ErrorScreen.defaultTitle)).dx,
      moreOrLessEquals(middle, epsilon: 1),
    );
    expect(
      tester.getCenter(panel.labeled("Retry")).dx,
      moreOrLessEquals(middle, epsilon: 1),
    );
  });

  testWidgets("what the machine says about a failure can be copied", (
    tester,
  ) async {
    final clipboard = tester.recordClipboard();
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(
        ErrorScreen(details: "The Realm did not answer"),
      ),
    );
    expect(panel.shows(ErrorScreen.defaultTitle), isTrue);

    await panel.tapOn(find.text("Copy details"));

    expect(clipboard, ["The Realm did not answer"]);
  });
}
