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
    bool motion = true,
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
      motion: motion,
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

  testWidgets("pointing at an answer makes the clock linger, and leaving "
      "clears it", (tester) async {
    final panel = await show(tester, at: "The answers");
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final clock = panel.container.read(storyClockProvider);
    expect(clock.lingers, isFalse);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(answering(0)));
    await tester.pump();
    expect(clock.lingers, isTrue);

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(clock.lingers, isFalse);
  });

  testWidgets("the quest is no larger than what it says", (tester) async {
    await show(tester, at: "Quest done");
    await run(tester, const Duration(seconds: 1));
    final plate = find
        .ancestor(
          of: find.text(tale.task!.text),
          matching: find.byType(Padding),
        )
        .first;
    expect(tester.getSize(plate).height, lessThan(80));
  });

  testWidgets("it waits while something covers it", (tester) async {
    final panel = await show(tester, shown: false);
    await run(tester, const Duration(seconds: 2));
    expect(panel.container.read(storyClockProvider).at, 0);
  });

  // A blur needs a texture as large as what it blurs. The engine leaves out
  // what does not fit in one, and then the light flashes.
  testWidgets("no light goes far outside the picture", (tester) async {
    final panel = await show(tester);
    tester.view.devicePixelRatio = 2;
    await tester.pump();
    final clock = panel.container.read(storyClockProvider);
    final world = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(StoryStage),
            matching: find.byType(CustomPaint),
          ),
        )
        .firstWhere(
          (paint) => paint.size == Size.infinite && paint.painter != null,
        );
    final near = place.inflate(place.longestSide);
    final canvas = _KeepsBlurred();
    while (clock.at < tale.ends - 0.1) {
      world.painter!.paint(canvas, place.size);
      clock.advance(const Duration(milliseconds: 50));
    }
    expect(canvas.blurred, isNotEmpty);
    expect(
      canvas.blurred.where((blurred) => near.expandToInclude(blurred) != near),
      isEmpty,
    );
  });

  testWidgets("without motion it is one picture, with both endings", (
    tester,
  ) async {
    final panel = await show(tester, motion: false);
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

/// Keeps where blurred shapes are, and draws nothing.
class _KeepsBlurred implements Canvas {
  final blurred = <Rect>[];

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.maskFilter != null) blurred.add(path.getBounds());
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}
