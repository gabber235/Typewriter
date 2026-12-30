import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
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
