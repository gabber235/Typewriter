import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final cues = [
    for (var row = 0; row < 8; row++)
      CueSpec.segment(
        "Cue $row",
        track: "Track $row",
        from: 0,
        to: 60,
        says: "The whole story of cue $row",
      ),
  ];

  Future<PanelDriver> open(WidgetTester tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(CueTimeline(cues, selectable: true)),
    );
    await panel.settle();
    return panel;
  }

  double height(PanelDriver panel, int row) =>
      panel.item("Cue $row").rect.height;

  Finder edge(int row) => find.byKey(ValueKey(("height", "Track $row")));

  Future<void> scroll(WidgetTester tester, Offset at, double by) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: Offset(0, by)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
  }

  testWidgets("scrolling with Alt sizes all tracks and keeps what is under the "
      "pointer there", (tester) async {
    final panel = await open(tester);
    final at = panel.item("Cue 3").rect.center;

    for (final (by, taller) in [(-400.0, true), (250.0, false)]) {
      final before = height(panel, 3);
      await scroll(tester, at, by);
      expect(height(panel, 3) > before, taller);
      expect(panel.item("Cue 3").rect.center.dy, closeTo(at.dy, 0.5));
    }
    await scroll(tester, at, 400);
    expect(height(panel, 0), lessThan(50));
    expect(height(panel, 7), closeTo(height(panel, 0), 0.01));
  });

  testWidgets("dragging the edge of one header sizes that track only and stays "
      "under the hand", (tester) async {
    final panel = await open(tester);
    final below = panel.item("Cue 2").rect;
    final hand = await tester.startGesture(
      tester.getCenter(edge(1)),
      kind: PointerDeviceKind.mouse,
    );
    await hand.moveBy(const Offset(0, 40));
    await hand.moveBy(const Offset(0, 40));
    await tester.pump();

    expect(panel.item("Cue 2").rect.top, closeTo(below.top + 80, 0.5));
    expect(height(panel, 1), closeTo(132, 0.5));
    expect(height(panel, 0), 52);
    await hand.up();
    await panel.settle();
    expect(height(panel, 1), closeTo(132, 0.5));

    // A double click brings it back.
    await tester.tap(edge(1), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(edge(1), kind: PointerDeviceKind.mouse);
    await panel.settle();
    expect(height(panel, 1), closeTo(52, 0.5));
  });

  testWidgets("the keys size the track of the cue a person is on, all tracks, "
      "and bring both back", (tester) async {
    final panel = await open(tester);
    await panel.tabTo("Cue 1");

    await panel.press(LogicalKeyboardKey.keyI);
    await panel.settle();
    expect(height(panel, 1), closeTo(65, 0.5));
    expect(height(panel, 0), 52);

    await panel.pressShifted(LogicalKeyboardKey.keyA);
    await panel.settle();
    expect(height(panel, 1), closeTo(52, 0.5));
    expect(height(panel, 0), closeTo(41.6, 0.5));

    await panel.press(LogicalKeyboardKey.keyA);
    await panel.press(LogicalKeyboardKey.keyO);
    await panel.settle();
    expect(height(panel, 1), closeTo(52, 0.5));

    await panel.press(LogicalKeyboardKey.keyA);
    await panel.pressShifted(LogicalKeyboardKey.keyI);
    await panel.pressShifted(LogicalKeyboardKey.keyO);
    await panel.settle();
    expect(height(panel, 0), closeTo(52, 0.5));
    expect(height(panel, 1), closeTo(52, 0.5));
  });

  testWidgets("the buttons above the headers size all tracks", (tester) async {
    final panel = await open(tester);
    await tester.tap(find.bySemanticsLabel("Lower tracks"));
    await panel.settle();
    expect(height(panel, 0), lessThan(52));
    await tester.tap(find.bySemanticsLabel("Taller tracks"));
    await panel.settle();
    expect(height(panel, 0), closeTo(52, 0.5));
  });

  testWidgets("a low cue keeps its name and a tall one tells what it says", (
    tester,
  ) async {
    final panel = await open(tester);
    expect(find.text("The whole story of cue 0"), findsNothing);
    final at = panel.item("Cue 0").rect.center;

    await scroll(tester, at, 2000);
    await panel.settle();
    final name = tester.widget<Text>(find.text("Cue 0"));
    expect(name.style!.fontSize, greaterThanOrEqualTo(12));
    expect(
      tester.getRect(find.text("Cue 0")).height,
      lessThanOrEqualTo(height(panel, 0)),
    );

    await scroll(tester, at, -4000);
    await panel.settle();
    expect(find.text("The whole story of cue 0"), findsOneWidget);
  });

  testWidgets("a tall cue that is too narrow for its name beside the icon has "
      "its words below each other", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        CueTimeline(const [
          CueSpec.segment(
            "A narrow one",
            track: "Track",
            from: 0,
            to: 10,
            says: "It still has words",
          ),
          CueSpec.segment("Next", track: "Track", from: 11, to: 90),
        ]),
      ),
    );
    await panel.settle();
    expect(find.text("It still has words"), findsNothing);
    await scroll(tester, panel.item("Next").rect.center, -400);
    await panel.settle();
    final cue = panel.item("A narrow one").rect;
    final words = tester.getRect(find.text("It still has words"));
    expect(cue.contains(words.topLeft), isTrue);
    expect(cue.contains(words.bottomRight), isTrue);
  });

  testWidgets("a low cue can still be dragged to another moment", (
    tester,
  ) async {
    final timeline = CueTimeline(cues);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(timeline),
    );
    await panel.settle();
    await scroll(tester, panel.item("Cue 0").rect.center, 2000);
    await panel.settle();
    final rect = panel.item("Cue 5").rect;
    final hand = await tester.startGesture(rect.center);
    await hand.moveBy(const Offset(kTouchSlop + 2, 0));
    await hand.moveBy(Offset(10 * rect.width / 61, 0));
    await hand.up();
    await panel.settle();

    expect(timeline.commits.single.single.id, "Cue 5");
    expect(timeline.commits.single.single.start, greaterThan(5));
  });

  testWidgets("the heights are there again when a person comes back", (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final bucket = PageStorageBucket();
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        PageStorage(
          bucket: bucket,
          child: ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, shown, _) =>
                shown ? CueTimeline(cues) : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await panel.settle();
    await scroll(tester, panel.item("Cue 0").rect.center, 80);
    await panel.settle();
    final low = height(panel, 0);

    shown.value = false;
    await panel.settle();
    shown.value = true;
    await panel.settle();
    expect(low, lessThan(50));
    expect(height(panel, 0), closeTo(low, 0.1));
  });

  testWidgets("without motion a new height is there at once", (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final panel = await open(tester);
    await tester.tap(find.bySemanticsLabel("Lower tracks"));
    await tester.pump();
    expect(height(panel, 0), closeTo(41.6, 0.5));
  });
}
