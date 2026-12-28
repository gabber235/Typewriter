import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

import "../../integration_test/support/panel.dart";

void main() {
  testWidgets("a scenario opens a realm's card while every frame takes longer "
      "than a double click may", (tester) async {
    final host = service("host", organization: acme.organizationId);
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesBackend(
        services: [host],
        topology: topologySnapshot(
          hosts: [paperHost("host")],
          realms: [realmInstance("story", host: "host")],
        ),
      ),
    ]);
    _slowFrames(tester);

    await Panel.over(tester).open("Realm");

    expect(panel.container.read(realmIdProvider)?.id, "story");
  });

  testWidgets("a passed scenario ends while the message it proved still shows, "
      "however slow the frames are", (tester) async {
    await tester.pumpPanel(
      [signedIn(ada, organization: acme)],
      at: PanelLocation.component(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showErrorSnackBar(context, "No access"),
              child: const Text("Enter"),
            ),
          ),
        ),
      ),
    );
    final scenario = Panel.over(tester);
    await scenario.press("Enter");
    await scenario.expectVisible("No access");
    _slowFrames(tester);

    await scenario.holdResult();

    expect(find.text("No access"), findsOne);
  });
}

/// Makes every pump until the test ends draw a frame that takes longer than the
/// time a double click has, as on a runner without a GPU.
void _slowFrames(WidgetTester tester) {
  var slow = true;
  addTearDown(() => slow = false);
  void drawNext() => tester.binding
    ..addPostFrameCallback((_) {
      if (!slow) return;
      unawaited(tester.binding.delayed(kDoubleTapTimeout * 1.5));
      drawNext();
    })
    ..scheduleFrame();

  drawNext();
}
