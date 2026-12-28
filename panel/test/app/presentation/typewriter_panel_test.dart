import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("routed pages show no debug banner", (tester) async {
    await tester.pumpPanel([signedIn(ada, organization: acme)]);

    expect(find.byType(CheckedModeBanner), findsNothing);
  });

  for (final (name, startup, screen) in [
    ("while startup resolves", startupPending, "Connecting to Typewriter"),
    (
      "after startup failed",
      unreachableAtStartup(StartupDependency.telemetry),
      "Typewriter could not start",
    ),
  ]) {
    testWidgets("the startup screen shows no debug banner $name", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([signedIn(ada), startup]);
      await tester.pump(const Duration(milliseconds: 300));

      expect(panel.shows(screen), isTrue);
      expect(find.byType(CheckedModeBanner), findsNothing);
    });
  }
}
