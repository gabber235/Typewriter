import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final data = timeline()
      .track(
        elements: [
          TimelineElementDsl.segment("left", 0, 9),
          TimelineElementDsl.segment("right", 10, 30),
          TimelineElementDsl.segment("apart", 40, 50),
        ],
      )
      .track(elements: [TimelineElementDsl.segment("elsewhere", 31, 35)])
      .build();
  final layout = data.layout();
  TimelineEdge edge(String id, {required bool atStart}) =>
      TimelineEdge(TimelineIdentifier(id), atStart: atStart);

  test("an edge touches the segment right beside it in its row", () {
    expect(
      data.neighbourOf(edge("left", atStart: false), layout),
      edge("right", atStart: true),
    );
    expect(
      data.neighbourOf(edge("right", atStart: true), layout),
      edge("left", atStart: false),
    );
    expect(data.neighbourOf(edge("right", atStart: false), layout), isNull);
    expect(data.neighbourOf(edge("apart", atStart: true), layout), isNull);
  });

  TimelineController resizing() {
    final resize = data.resizeOf(edge("left", atStart: false), layout)!;
    return timelineController()..startInteractionSession(
      previews: [resize.own],
      neighbour: resize.neighbour,
    );
  }

  List<(String, int, int)> frames(TimelineController controller) => [
    for (final preview in controller.previews)
      (preview.id.id, preview.startFrame, preview.endFrame),
  ];

  test("an edge moves by itself", () {
    final controller = resizing()..updateInteraction(-36);

    expect(frames(controller), [("left", 0, 6)]);
  });

  test("the neighbour goes along for as long as a person asks for both", () {
    final controller = resizing()..updateInteraction(-36, together: true);
    expect(frames(controller), [("left", 0, 6), ("right", 7, 30)]);

    controller.updateInteraction(-36);
    expect(frames(controller), [("left", 0, 6)]);

    controller.updateInteraction(60, together: true);
    expect(frames(controller), [("left", 0, 14), ("right", 15, 30)]);
  });

  test("two edges that move together never come apart", () {
    final controller = resizing()..updateInteraction(-1200, together: true);
    expect(frames(controller), [("left", 0, 0), ("right", 1, 30)]);

    controller.updateInteraction(1200, together: true);
    expect(frames(controller), [("left", 0, 29), ("right", 30, 30)]);
  });
}
