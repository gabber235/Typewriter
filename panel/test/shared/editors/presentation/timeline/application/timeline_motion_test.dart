import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const cue = TimelineIdentifier("cue");
  TimelineData scene({int from = 0, bool second = false, bool other = true}) {
    final tracks = timeline().track(
      id: "first",
      elements: [
        TimelineElementDsl.segment("cue", from, from + 20),
        if (second) TimelineElementDsl.segment("over", 0, 20),
      ],
    );
    if (other) {
      tracks.track(
        id: "second",
        elements: [TimelineElementDsl.segment("below", 0, 10)],
      );
    }
    return tracks.build();
  }

  TimelineMotion following(TimelineData data) =>
      TimelineMotion()..to(data, animate: true);

  test("what it shows first is in its place at once", () {
    final motion = following(scene());

    expect(motion.moves, isFalse);
    expect(motion.poseIn(scene(), cue).shown, 1);
    expect(motion.tracks.map((track) => track.top), [0, 1]);
  });

  test("a segment glides to its new frames without passing them", () {
    final motion = following(scene())..to(scene(from: 40), animate: true);

    var before = 0.0;
    for (var frame = 0; frame < 40; frame++) {
      motion.tick(const Duration(milliseconds: 16));
      final start = motion.poseIn(scene(from: 40), cue).start;
      expect(start, inInclusiveRange(before, 40));
      before = start;
    }
    expect(before, 40);
    expect(motion.moves, isFalse);
  });

  test("what goes to another owner sets off from where it was seen", () {
    final style = TimelineStyle.fallback(buildTheme(Brightness.light));
    final data = timeline()
        .track(
          id: "first",
          elements: [
            .segment("holder", 10, 60, [.segment("cue", 5, 20)]),
          ],
        )
        .build();
    final motion = TimelineMotion();
    Rect seen(List<TimelinePreview> previews) {
      final layout = data.layout(previews: previews);
      motion.follow(layout, sizeOf: (_) => style.lanes.at(1), animate: true);
      return const TimelinePlacementEngine()
          .build(
            layout: layout,
            viewport: defaultTimelineViewport,
            style: style,
            motion: motion,
          )
          .placementById[cue]!
          .rect;
    }

    final before = seen(const []);
    final out = data.movePreview(cue, into: const TimelineIdentifier("first"))!;
    expect(seen([out]), rectMoreOrLessEquals(before));
    motion.finish();
    expect(seen([out]).top, greaterThan(before.top));
  });

  test("rows make room gradually when a track needs one more", () {
    final motion = following(scene())..to(scene(second: true), animate: true);
    expect(motion.tracks.last.top, 1);

    motion.tick(const Duration(milliseconds: 60));
    expect(motion.tracks.last.top, inExclusiveRange(1, 2));

    motion.finish();
    expect(motion.tracks.last.top, 2);
  });

  test("a new size counts at once, and what glides goes on from there", () {
    final motion = following(scene())..to(scene(), animate: true, tall: true);
    expect(motion.moves, isFalse);
    expect(motion.tracks.last.top, 3);

    motion
      ..to(scene(second: true), animate: true, tall: true)
      ..tick(const Duration(milliseconds: 60));
    final gliding = motion.tracks.last.top;
    expect(gliding, inExclusiveRange(3, 6));
    motion.to(scene(second: true), animate: true);
    expect(motion.tracks.last.top, closeTo(2 - (6 - gliding), 0.001));
  });

  test("a track on its way already has its new segments", () {
    final motion = following(scene())..to(scene(from: 40), animate: true);

    final element = motion.tracks.first.layout.placements.single.element;
    expect(element.startFrame, 40);
  });

  test("a track that leaves stays until it is gone", () {
    final motion = following(scene())
      ..to(scene(other: false), animate: true)
      ..tick(const Duration(milliseconds: 60));

    expect(motion.tracks, hasLength(2));
    expect(motion.tracks.last.shown, inExclusiveRange(0, 1));
    motion.finish();
    expect(motion.tracks, hasLength(1));
  });

  group("the marks on the ruler", () {
    TimelinePlacedElement at(
      int from, {
      String id = "cue",
      bool held = false,
    }) => TimelinePlacedElement(
      trackId: const TimelineIdentifier("first"),
      element: TimelineElementDsl.segment(id, from, from + 20).build(null),
      laneIndex: 0,
      rect: Rect.zero,
      previewState: held
          ? TimelinePreviewState.active
          : TimelinePreviewState.none,
      frames: (from, from + 20),
    );
    const step = Duration(milliseconds: 16);

    test("come in where they belong, also right after another element", () {
      final motion = TimelineMotion()
        ..point(at(0), animate: true)
        ..finish()
        ..point(at(60, id: "next"), animate: true)
        ..tick(step);

      expect(motion.span?.start, 60);
      expect(motion.span?.shown, lessThan(0.5));
    });

    test("follow what is held", () {
      final motion = TimelineMotion()
        ..point(at(0, held: true), animate: true)
        ..finish()
        ..point(at(10, held: true), animate: true)
        ..tick(step);

      expect(motion.span?.start, inExclusiveRange(0, 10));
      expect(motion.span?.shown, 1);
    });
  });

  test("everything is in its place at once with reduced motion", () {
    final motion = following(scene())..to(scene(from: 40), animate: false);

    expect(motion.moves, isFalse);
    expect(motion.poseIn(scene(from: 40), cue).start, 40);
  });
}

extension on TimelineMotion {
  void to(TimelineData data, {required bool animate, bool tall = false}) =>
      follow(
        data.layout(),
        sizeOf: (_) => TimelineRowSize(
          lane: tall ? 3 : 1,
          nested: tall ? 3 : 1,
          gap: 0,
          padding: 0,
        ),
        animate: animate,
      );

  TimelinePose poseIn(TimelineData data, TimelineIdentifier id) =>
      poseOf(data.layout().placementsById[id]!);
}
