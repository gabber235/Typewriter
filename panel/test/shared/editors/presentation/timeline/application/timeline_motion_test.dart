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

  test("rows make room gradually when a track needs one more", () {
    final motion = following(scene())..to(scene(second: true), animate: true);
    expect(motion.tracks.last.top, 1);

    motion.tick(const Duration(milliseconds: 60));
    expect(motion.tracks.last.top, inExclusiveRange(1, 2));

    motion.finish();
    expect(motion.tracks.last.top, 2);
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

  test("everything is in its place at once with reduced motion", () {
    final motion = following(scene())..to(scene(from: 40), animate: false);

    expect(motion.moves, isFalse);
    expect(motion.poseIn(scene(from: 40), cue).start, 40);
  });
}

extension on TimelineMotion {
  void to(TimelineData data, {required bool animate}) => follow(
    data.layout(),
    heightOf: (track) => track.laneCount.toDouble(),
    animate: animate,
  );

  TimelinePose poseIn(TimelineData data, TimelineIdentifier id) =>
      poseOf(data.layout().placementsById[id]!);
}
