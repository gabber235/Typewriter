import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final tale = storyTales.first;

void main() {
  const place = Rect.fromLTWH(20, 20, 760, 560);

  Future<PanelDriver> show(
    WidgetTester tester, {
    String at = "The beginning",
    bool shown = true,
  }) async {
    final panel = await tester.pumpPanel(
      const [livelyCharacter, _TellsTheGatekeeper()],
      at: PanelLocation.component(
        TickerMode(
          enabled: shown,
          child: const StoryStage(
            place: place,
            world: place,
            words: AxisDirection.left,
          ),
        ),
      ),
      settle: false,
    );
    await tester.eventually(() async {
      // The engine reads the picture of the world outside of the test's time.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(
        panel.container.read(storyPixelsProvider).hasValue &&
            panel.container.read(characterFileProvider).hasValue,
        isTrue,
      );
    });
    panel.container
        .read(storyClockProvider)
        .advance(Duration(microseconds: (tale.moments[at]! * 1e6).round()));
    return panel;
  }

  Future<void> run(WidgetTester tester, Duration time) async {
    const frame = Duration(milliseconds: 32);
    for (var gone = Duration.zero; gone < time; gone += frame) {
      await tester.pump(frame);
    }
  }

  Finder answering(int answer) =>
      find.widgetWithText(Pressable, tale.question!.answers[answer]);

  testWidgets("an answer of the person is what happens", (tester) async {
    final panel = await show(tester, at: "The answers");
    await run(tester, const Duration(seconds: 1));
    await tester.tap(answering(1));
    await run(tester, const Duration(seconds: 1));
    expect(find.text("Dirt tower"), findsOneWidget);
    expect(panel.container.read(storyClockProvider).chosen, 1);
  });

  testWidgets("it waits for somebody who points at an answer", (tester) async {
    final panel = await show(tester, at: "The answers");
    await run(tester, const Duration(seconds: 1));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(answering(0)));
    await run(tester, const Duration(seconds: 7));
    final clock = panel.container.read(storyClockProvider);
    expect(clock.moment.value.asks, isTrue);
    await mouse.moveTo(Offset.zero);
    await run(tester, const Duration(seconds: 6));
    expect(clock.moment.value.asks, isFalse);
  });

  testWidgets("it waits while something covers it", (tester) async {
    final panel = await show(tester, shown: false);
    await run(tester, const Duration(seconds: 2));
    expect(panel.container.read(storyClockProvider).at, 0);
  });

  testWidgets("without motion it is one picture, with both endings", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await show(tester);
    await panel.settle();
    final clock = panel.container.read(storyClockProvider);
    expect(clock.at, tale.rests);
    for (final index in [0, 1]) {
      await tester.tap(answering(index));
      await panel.settle();
      expect((clock.at, clock.chosen), (tale.rests, index));
    }
    expect(tester.binding.transientCallbackCount, 0);
  });
}

/// The first story from its beginning, instead of any of them.
final class _TellsTheGatekeeper extends Trait {
  const _TellsTheGatekeeper();

  @override
  Slot get slot => const Slot("story of the sign in page");

  @override
  String get description => "the story of the gatekeeper";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    storyClockProvider.overrideWith((ref) {
      final clock = StoryClock(tale: tale);
      ref.onDispose(clock.dispose);
      return clock;
    }),
  );
}
