import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/support/story.dart";

void main() {
  testWidgets("a dialog of the panel opens inside its story", (tester) async {
    keepOffline();
    tester.view
      ..physicalSize = const Size(1800, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Stories run endless animations, so nothing here waits to settle.
    Future<void> run() async {
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      Widgetbook.material(
        initialRoute: "/?path=panel/story",
        directories: [
          WidgetbookComponent(
            name: "Panel",
            useCases: [
              WidgetbookUseCase(
                name: "Story",
                builder: (_) => Story([signedIn(ada, organization: acme)]),
              ),
            ],
          ),
        ],
      ),
    );
    await run();
    await tester.tapAt(tester.getCenter(find.byType(PanelStage)));
    await run();

    await tester.sendKeyEvent(
      LogicalKeyboardKey.question,
      physicalKey: PhysicalKeyboardKey.slash,
      platform: "macos",
    );
    await run();

    expect(
      find.descendant(
        of: find.byType(PanelStage),
        matching: find.text(NavigationCommands.group.label),
      ),
      findsOneWidget,
    );
  });
}
