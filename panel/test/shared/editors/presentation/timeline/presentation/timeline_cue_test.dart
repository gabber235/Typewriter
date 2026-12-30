import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final drags = [
    (
      name: "dragging a segment moves it",
      cue: _scene,
      startEdge: false,
      committed: (id: _scene, start: 13, end: 23),
    ),
    (
      name: "dragging a segment's start edge resizes it",
      cue: _scene,
      startEdge: true,
      committed: (id: _scene, start: 13, end: 20),
    ),
    (
      name: "dragging a keyframe moves it",
      cue: _mark,
      startEdge: false,
      committed: (id: _mark, start: 13, end: 13),
    ),
  ];
  for (final drag in drags) {
    testWidgets("${drag.name}: the drag previews, release commits", (
      tester,
    ) async {
      final timeline = CueTimeline(_cues);
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(timeline),
      );
      final pixelsPerFrame =
          (panel.item(_mark).rect.center.dx -
              panel.item(_start).rect.center.dx) /
          10;
      final before = panel.item(drag.cue).rect;
      final grip = drag.startEdge
          ? before.centerLeft + const Offset(2, 0)
          : before.center;

      final gesture = await tester.startGesture(grip);
      // The first movement only wins the drag; it moves nothing.
      await gesture.moveBy(const Offset(kTouchSlop + 2, 0));
      await tester.pump();
      await gesture.moveBy(Offset(3 * pixelsPerFrame, 0));

      await panel.eventually(
        () => expect(
          panel.item(drag.cue).rect.left - before.left,
          closeTo(3 * pixelsPerFrame, 1),
          reason: "the cue shows where the drag takes it",
        ),
      );
      expect(timeline.commits, isEmpty);

      await gesture.up();
      await panel.settle();

      expect(timeline.commits, [
        [drag.committed],
      ]);
    });
  }

  for (final (name, inset, alt, committed) in [
    (
      "the edge of a segment moves by itself",
      8.0,
      false,
      [(id: _after, start: 26, end: 40)],
    ),
    (
      "the seam between two segments moves both",
      1.0,
      false,
      [(id: _after, start: 26, end: 40), (id: _scene, start: 10, end: 25)],
    ),
    (
      "holding Alt moves both from anywhere on the edge",
      8.0,
      true,
      [(id: _after, start: 26, end: 40), (id: _scene, start: 10, end: 25)],
    ),
  ]) {
    testWidgets(name, (tester) async {
      final timeline = CueTimeline(const [
        ..._cues,
        CueSpec.segment(_after, track: "Scenes", from: 21, to: 40),
      ]);
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(timeline),
      );
      final pixelsPerFrame = panel.item(_scene).rect.width / 11;
      if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);

      final gesture = await tester.startGesture(
        panel.item(_after).rect.centerLeft + Offset(inset, 0),
      );
      await gesture.moveBy(const Offset(kTouchSlop + 2, 0));
      await tester.pump();
      await gesture.moveBy(Offset(5 * pixelsPerFrame, 0));
      await gesture.up();
      if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await panel.settle();

      expect(timeline.commits, [committed]);
    });
  }

  testWidgets("the timeline scrolls along with a drag at its side", (
    tester,
  ) async {
    final timeline = CueTimeline(_cues);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(timeline),
    );
    final plane = tester.getRect(find.byType(TimelinePlane));
    final gesture = await tester.startGesture(panel.item(_scene).rect.center);
    await gesture.moveBy(const Offset(kTouchSlop + 2, 0));
    await gesture.moveTo(
      Offset(plane.right - 4, panel.item(_scene).rect.center.dy),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final start = panel.item(_start).rect.left;
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(panel.item(_scene).rect.center.dx, lessThan(plane.right));
    expect(panel.item(_start).rect.left, lessThan(start - 50));
    await gesture.up();
    await panel.settle();
    expect(timeline.commits.single.single.start, greaterThan(17));
  });

  testWidgets("a held cue that scrolls out of sight still lands", (
    tester,
  ) async {
    final timeline = CueTimeline([
      ..._cues,
      for (var row = 0; row < 40; row++)
        CueSpec.segment("Row $row", track: "Track $row", from: 0, to: 40),
    ]);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(timeline),
    );
    final plane = tester.getRect(find.byType(TimelinePlane));
    final gesture = await tester.startGesture(panel.item(_scene).rect.center);
    await gesture.moveBy(const Offset(kTouchSlop + 2, 0));
    await tester.pump();
    final width = panel.item(_scene).rect.width / 11;
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: plane.center,
        scrollDelta: const Offset(0, 5000),
      ),
    );
    await tester.pump();
    await gesture.moveBy(Offset(3 * width, 0));
    await tester.pump();
    await gesture.up();
    await panel.settle();

    expect(timeline.commits, [
      [(id: _scene, start: 13, end: 23)],
    ]);
    expect(panel.shows("MOVE"), isFalse);
  });

  testWidgets("a held cue that somebody deletes ends the drag", (tester) async {
    final cues = ValueNotifier(_cues);
    addTearDown(cues.dispose);
    final timelines = <CueTimeline>[];
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ValueListenableBuilder(
          valueListenable: cues,
          builder: (context, cues, _) {
            timelines.add(CueTimeline(cues));
            return timelines.last;
          },
        ),
      ),
    );
    final gesture = await tester.startGesture(panel.item(_scene).rect.center);
    await gesture.moveBy(const Offset(kTouchSlop + 2, 0));
    await tester.pump();
    expect(panel.shows("MOVE"), isTrue);

    cues.value = [
      for (final cue in _cues)
        if (cue.label != _scene) cue,
    ];
    await panel.settle();
    expect(panel.shows("MOVE"), isFalse);

    cues.value = _cues;
    await gesture.moveBy(const Offset(40, 0));
    await gesture.up();
    await panel.settle();
    expect([for (final timeline in timelines) ...timeline.commits], isEmpty);
  });

  testWidgets("a timeline that closes during a drag leaves no mode behind", (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Column(
          children: [
            const ModeDisplayWidget(),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: shown,
                builder: (context, shown, _) =>
                    shown ? CueTimeline(_cues) : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
    final gesture = await tester.startGesture(panel.item(_scene).rect.center);
    await gesture.moveBy(const Offset(kTouchSlop + 2, 0));
    await tester.pump();
    expect(panel.shows("MOVE"), isTrue);

    shown.value = false;
    await panel.settle();
    expect(panel.shows("MOVE"), isFalse);
    await gesture.up();
  });

  testWidgets("the ruler marks a cue once the pointer rests on it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(CueTimeline(_cues)),
    );
    (int, int)? marked() =>
        switch (tester.widget<TimelineRuler>(find.byType(TimelineRuler)).span) {
          final span? => (span.first, span.last),
          null => null,
        };
    final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(pointer.removePointer);
    await pointer.addPointer(location: Offset.zero);
    for (final id in [_scene, _start, _scene, _mark]) {
      await pointer.moveTo(panel.item(id).rect.center);
      await tester.pump(const Duration(milliseconds: 60));
      expect(marked(), isNull, reason: "the pointer only passes $id");
    }

    await pointer.moveTo(panel.item(_scene).rect.center);
    await panel.eventually(() => expect(marked(), (10, 20)));
  });

  group("what gets selected from elsewhere", () {
    final cues = [
      for (var row = 0; row < 14; row++)
        for (final at in [0, 100, 200])
          CueSpec.segment(
            "$row at $at",
            track: "Track $row",
            from: at,
            to: at + 20,
          ),
    ];
    void select(PanelDriver panel, String id) => panel.container
        .read(selectionProvider.notifier)
        .selectAll([TestSelectableIdentifier(id: id)]);

    Future<(PanelDriver, Rect)> open(WidgetTester tester) async {
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(CueTimeline(cues, selectable: true)),
      );
      await panel.settle();
      final plane = tester.getRect(find.byType(TimelinePlane));
      return (panel, plane);
    }

    testWidgets("comes to the middle when it is out of sight", (tester) async {
      final (panel, plane) = await open(tester);
      await tester.sendEventToBinding(
        PointerScaleEvent(position: plane.topLeft, scale: 5),
      );
      await panel.settle();

      select(panel, "7 at 100");
      await panel.settle();
      final there = panel.item("7 at 100").rect.center;
      expect(there.dx, closeTo(plane.center.dx, 2));
      expect(there.dy, closeTo(plane.center.dy, 2));

      select(panel, "3 at 100");
      await panel.settle();
      expect(
        panel.item("3 at 100").rect.center.dy,
        closeTo(plane.center.dy, 2),
      );
    });

    testWidgets("stays where it is when it shows", (tester) async {
      final (panel, _) = await open(tester);
      final before = panel.item("0 at 200").rect;

      select(panel, "0 at 200");
      await panel.settle();
      expect(panel.item("0 at 200").rect, before);
    });

    testWidgets("is in the middle when the timeline opens", (tester) async {
      final shown = ValueNotifier(false);
      addTearDown(shown.dispose);
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, shown, _) => shown
                ? CueTimeline(cues, selectable: true)
                : const SizedBox.shrink(),
          ),
        ),
      );
      select(panel, "7 at 100");
      shown.value = true;
      await panel.settle();

      final plane = tester.getRect(find.byType(TimelinePlane));
      expect(
        panel.item("7 at 100").rect.center.dy,
        closeTo(plane.center.dy, 2),
      );
    });
  });

  testWidgets("tapping a cue opens it", (tester) async {
    final timeline = CueTimeline(_cues);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(timeline),
    );

    await panel.item(_scene).select();
    await panel.item(_mark).select();

    expect(timeline.opened, [_scene, _mark]);
    expect(timeline.commits, isEmpty);
  });
}

const _scene = "Scene";
const _after = "After";
const _start = "Start";
const _mark = "Mark";

/// Resource cues as the resources layout builds them: a segment from frame 10
/// to 20 on one track, keyframes at 0 and 10 on another.
const _cues = [
  CueSpec.segment(_scene, track: "Scenes", from: 10, to: 20),
  CueSpec.keyframe(_start, track: "Marks", at: 0),
  CueSpec.keyframe(_mark, track: "Marks", at: 10),
];
