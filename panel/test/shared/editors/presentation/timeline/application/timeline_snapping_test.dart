import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Every frame is 2 pixels wide and the ruler has a step every 50 frames.
const _pixels = 2.0;
const _step = 50;

void main() {
  final data = timeline()
      .track(
        elements: [
          TimelineElementDsl.segment("held", 10, 19),
          TimelineElementDsl.segment("other", 80, 109),
        ],
      )
      .track(elements: [TimelineElementDsl.keyframe("mark", 133)])
      .build();
  final snapping = TimelineSnapping(
    data,
    held: {const TimelineIdentifier("held")},
  );
  final move = data.movePreview(const TimelineIdentifier("held"))!;
  int? delta(double wanted, {double pixels = _pixels, TimelinePreview? edit}) =>
      snapping.deltaFor(
        [edit ?? move],
        wanted,
        pixelsPerFrame: pixels,
        rulerStep: _step,
      );

  test("a segment comes to rest right before or after another", () {
    expect(delta(58), 60, reason: "its end at the start of the other");
    expect(delta(101), 100, reason: "its start after the end of the other");
    expect(delta(71), 70, reason: "both begin together");
  });

  test("it is only pulled by what is near on the screen", () {
    expect(delta(65.1), isNull);
    expect(delta(58, pixels: 10), isNull);
  });

  test("the ruler pulls where nothing else does", () {
    expect(delta(138), 140);
    expect(delta(137), isNull);
    expect(delta(30.5), 30, reason: "its end on 50");
  });

  test("only the edge that moves is pulled", () {
    final end = data.resizeEndPreview(const TimelineIdentifier("held"))!;
    expect(delta(58, edit: end), 60);
    expect(delta(71, edit: end), isNull);
  });

  test("a line marks every side that rests on something", () {
    expect(snapping.guidesFor([move.update(60)], rulerStep: _step), {
      const TimelineGuide(80),
    });
    expect(snapping.guidesFor([move.update(47)], rulerStep: _step), isEmpty);
  });

  test("a moment rests on the frames of others", () {
    final moments = TimelineSnapping(
      data,
      held: {const TimelineIdentifier("mark")},
    );
    final mark = data.movePreview(const TimelineIdentifier("mark"))!;
    final found = moments.deltaFor(
      [mark],
      -25,
      pixelsPerFrame: _pixels,
      rulerStep: _step,
    )!;
    expect(found, -24, reason: "the last frame of the other");
    expect(moments.guidesFor([mark.update(found)], rulerStep: _step), {
      const TimelineGuide(109, moment: true),
    });
  });

  test("the controller is pulled until a person asks to go free", () {
    final controller = timelineController(pixelsPerFrame: _pixels)
      ..startInteractionSession(previews: [move], snapping: snapping)
      ..updateInteraction(58 * _pixels, rulerStep: _step);
    expect(controller.previews.single.startFrame, 70);
    expect(controller.guides, {const TimelineGuide(80)});

    controller.updateInteraction(58 * _pixels);
    expect(controller.previews.single.startFrame, 68);
    expect(controller.guides, isEmpty);
  });
}
