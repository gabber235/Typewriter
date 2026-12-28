import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const question = "The lamps went out.\nWill you light them?";

  Future<PanelDriver> show(WidgetTester tester, {bool shown = true}) async {
    final panel = await tester.pumpPanel(
      const [livelyCharacter],
      at: PanelLocation.component(
        TickerMode(enabled: shown, child: const StoryStage()),
      ),
      settle: false,
    );
    await tester.eventually(
      () => expect(
        panel.container.read(storyWorldFileProvider).hasValue &&
            panel.container.read(characterFileProvider).hasValue,
        isTrue,
      ),
    );
    return panel;
  }

  Future<void> run(WidgetTester tester, Duration time) async {
    const frame = Duration(milliseconds: 32);
    for (var gone = Duration.zero; gone < time; gone += frame) {
      await tester.pump(frame);
    }
  }

  testWidgets("what is typed is said in the game, and an answer is taken", (
    tester,
  ) async {
    await show(tester);
    expect(find.text(question), findsNothing);
    await run(tester, const Duration(seconds: 7));
    // On the page and in the game.
    expect(find.text(question), findsNWidgets(2));
    await tester.tap(find.text("What if I trip?"));
    await run(tester, const Duration(seconds: 1));
    expect(find.text("Then you need my torch."), findsNWidgets(2));
  });

  testWidgets("it waits while something covers it", (tester) async {
    await show(tester, shown: false);
    await run(tester, const Duration(seconds: 7));
    expect(find.text(question), findsNothing);
  });

  testWidgets("without motion it is one picture that says it all", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await show(tester);
    await panel.settle();
    expect(find.text(question), findsNWidgets(2));
    expect(find.text("What if I trip?"), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
