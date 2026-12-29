import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("TimelineController", () {
    test("keeps the zoom anchor stable under the pointer", () {
      final controller = timelineController()
        ..panBy(dx: 120, animate: false)
        ..zoomAt(
          localDx: 80,
          scaleDelta: 2,
          minPixelsPerFrame: 6,
          maxPixelsPerFrame: 48,
          animate: false,
        );

      expect(controller.pixelsPerFrame, 24);
      expect(controller.horizontalOffset, 320);
    });

    test("preserves viewport state while plane geometry is not ready", () {
      final controller = timelineController()..panBy(dx: 120, animate: false);
      final layout = timeline()
          .track(elements: [TimelineElementDsl.segment("segment", 0, 100)])
          .build()
          .layout();

      final applied = controller.resetZoom(
        const TimelineViewport(
          headerWidth: 200,
          planeWidth: 0,
          planeHeight: 800,
          horizontalOffset: 0,
          verticalOffset: 0,
          pixelsPerFrame: 10,
          overscanFrames: 0,
        ),
        layout,
        minPixelsPerFrame: 0.01,
        maxPixelsPerFrame: 56,
        animate: false,
      );

      expect(applied, isFalse);
      expect(controller.pixelsPerFrame, 12);
      expect(controller.horizontalOffset, 120);
    });

    test("preserves viewport state while timeline content is not ready", () {
      final controller = timelineController()..panBy(dx: 120, animate: false);

      final applied = controller.resetZoom(
        defaultTimelineViewport,
        timeline().build().layout(),
        minPixelsPerFrame: 0.01,
        maxPixelsPerFrame: 56,
        animate: false,
      );

      expect(applied, isFalse);
      expect(controller.pixelsPerFrame, 12);
      expect(controller.horizontalOffset, 120);
    });

    test("fits one keyframe as one display frame", () {
      final controller = timelineController();
      final layout = timeline()
          .track(elements: [TimelineElementDsl.keyframe("keyframe", 42)])
          .build()
          .layout();

      final applied = controller.resetZoom(
        defaultTimelineViewport,
        layout,
        minPixelsPerFrame: 0.01,
        maxPixelsPerFrame: 56,
        animate: false,
      );

      expect(applied, isTrue);
      expect(controller.pixelsPerFrame, 56);
      expect(controller.horizontalOffset, 2352);
    });

    test("fits ordinary content into the viewport", () {
      final controller = timelineController();
      final layout = timeline()
          .track(elements: [TimelineElementDsl.segment("segment", 10, 110)])
          .build()
          .layout();

      final applied = controller.resetZoom(
        defaultTimelineViewport,
        layout,
        minPixelsPerFrame: 0.01,
        maxPixelsPerFrame: 56,
        animate: false,
      );

      expect(applied, isTrue);
      expect(controller.pixelsPerFrame, 12);
      expect(controller.horizontalOffset, 120);
    });

    test("respects the minimum zoom while fitting long content", () {
      final controller = timelineController();
      final layout = timeline()
          .track(
            elements: [TimelineElementDsl.segment("segment", 0, 1_000_000)],
          )
          .build()
          .layout();

      final applied = controller.resetZoom(
        defaultTimelineViewport,
        layout,
        minPixelsPerFrame: 0.01,
        maxPixelsPerFrame: 56,
        animate: false,
      );

      expect(applied, isTrue);
      expect(controller.pixelsPerFrame, 0.01);
      expect(controller.horizontalOffset, 0);
    });

    test("clamps move previews while preserving duration", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [previewCue("cue").move(startFrame: 5, endFrame: 15)],
        )
        ..updateInteraction(-120);

      expect(firstTimelinePreview(controller)?.startFrame, 0);
      expect(firstTimelinePreview(controller)?.endFrame, 10);
    });

    test("updates all move previews in one interaction session", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [
            previewCue("cue_a").move(startFrame: 10, endFrame: 20),
            previewCue("cue_b").move(startFrame: 2, endFrame: 6),
          ],
        )
        ..updateInteraction(24);

      final session = controller.finishInteractionSession();
      final byId = {for (final preview in session) preview.id.id: preview};

      expect(byId["cue_a"]?.startFrame, 12);
      expect(byId["cue_a"]?.endFrame, 22);
      expect(byId["cue_b"]?.startFrame, 4);
      expect(byId["cue_b"]?.endFrame, 8);
      expect(firstTimelinePreview(controller), isNull);
      expect(controller.previews, isEmpty);
    });

    test("rounds interaction deltas near half frame thresholds", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [previewCue("cue").move(startFrame: 10, endFrame: 20)],
        )
        ..updateInteraction(5.9);

      expect(firstTimelinePreview(controller)?.startFrame, 10);
      expect(firstTimelinePreview(controller)?.endFrame, 20);

      controller
        ..updateInteraction(6.1)
        ..updateInteraction(5.9)
        ..updateInteraction(-5.9)
        ..updateInteraction(-6.1);

      expect(firstTimelinePreview(controller)?.startFrame, 9);
      expect(firstTimelinePreview(controller)?.endFrame, 19);
    });

    test("clamps resize previews and clears preview on finish", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [
            previewCue("cue").resizeStart(startFrame: 8, endFrame: 18),
          ],
        )
        ..updateInteraction(180);

      expect(firstTimelinePreview(controller)?.startFrame, 18);
      expect(firstTimelinePreview(controller)?.endFrame, 18);

      controller
        ..startInteractionSession(
          previews: [previewCue("cue").resizeEnd(startFrame: 8, endFrame: 18)],
        )
        ..updateInteraction(-180);

      expect(firstTimelinePreview(controller)?.startFrame, 8);
      expect(firstTimelinePreview(controller)?.endFrame, 8);

      final finished = controller.finishInteractionSession();
      expect(finished, hasLength(1));
      expect(finished.first, isA<ResizeEndTimelinePreview>());
      expect(finished.first.startFrame, 8);
      expect(finished.first.endFrame, 8);
      expect(firstTimelinePreview(controller), isNull);
    });

    test("keeps resize start unchanged when clamped at boundaries", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [
            previewCue("cue").resizeStart(startFrame: 0, endFrame: 12),
          ],
        )
        ..updateInteraction(-240);

      expect(firstTimelinePreview(controller)?.startFrame, 0);
      expect(firstTimelinePreview(controller)?.endFrame, 12);

      controller
        ..startInteractionSession(
          previews: [previewCue("cue").resizeStart(startFrame: 7, endFrame: 7)],
        )
        ..updateInteraction(240);

      expect(firstTimelinePreview(controller)?.startFrame, 7);
      expect(firstTimelinePreview(controller)?.endFrame, 7);
    });

    test("keeps resize end unchanged when clamped at start", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [previewCue("cue").resizeEnd(startFrame: 9, endFrame: 9)],
        )
        ..updateInteraction(-240);

      expect(firstTimelinePreview(controller)?.startFrame, 9);
      expect(firstTimelinePreview(controller)?.endFrame, 9);
    });

    test("updates paired resize previews in one session", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [
            previewCue("root_left").resizeEnd(startFrame: 10, endFrame: 30),
            previewCue("root_right").resizeStart(startFrame: 31, endFrame: 50),
          ],
        )
        ..updateInteraction(36);

      final session = controller.finishInteractionSession();
      final byId = {for (final preview in session) preview.id.id: preview};

      expect(byId["root_left"]?.startFrame, 10);
      expect(byId["root_left"]?.endFrame, 33);
      expect(byId["root_right"]?.startFrame, 34);
      expect(byId["root_right"]?.endFrame, 50);
    });

    test("segments that are resized together keep touching", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [
            previewCue("root_left").resizeEnd(startFrame: 10, endFrame: 10),
            previewCue("root_right").resizeStart(startFrame: 11, endFrame: 11),
          ],
        )
        ..updateInteraction(-240);

      final session = controller.finishInteractionSession();
      final byId = {for (final preview in session) preview.id.id: preview};

      expect(byId["root_left"]?.startFrame, 10);
      expect(byId["root_left"]?.endFrame, 10);
      expect(byId["root_right"]?.startFrame, 11);
      expect(byId["root_right"]?.endFrame, 11);
    });

    test(
      "returns final previews from finishInteractionSession and clears state",
      () {
        final controller = timelineController()
          ..startInteractionSession(
            previews: [previewCue("cue").move(startFrame: 3, endFrame: 9)],
          )
          ..updateInteraction(26);
        final finalPreview = firstTimelinePreview(controller);

        final finished = controller.finishInteractionSession();

        expect(finished, hasLength(1));
        expect(finished.first.id, finalPreview?.id);
        expect(finished.first, isA<MoveTimelinePreview>());
        expect(finished.first.startFrame, 5);
        expect(finished.first.endFrame, 11);
        expect(firstTimelinePreview(controller), isNull);
      },
    );

    test("keeps pan and zoom viewport offsets nonnegative", () {
      final controller = timelineController()
        ..panBy(dx: 180, dy: 40, animate: false)
        ..panBy(dx: -500, dy: -200, animate: false)
        ..zoomAt(
          localDx: 500,
          scaleDelta: 0.5,
          minPixelsPerFrame: 6,
          maxPixelsPerFrame: 48,
          animate: false,
        )
        ..panBy(dx: 10, dy: 25, animate: false)
        ..zoomAt(
          localDx: 0,
          scaleDelta: 2,
          minPixelsPerFrame: 6,
          maxPixelsPerFrame: 48,
          animate: false,
        );

      expect(controller.horizontalOffset, 20);
      expect(controller.verticalOffset, 25);
      expect(controller.horizontalOffset, greaterThanOrEqualTo(0));
      expect(controller.verticalOffset, greaterThanOrEqualTo(0));
    });

    test("shows what was let go until the caller has it", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [previewCue("cue").move(startFrame: 4, endFrame: 9)],
        )
        ..updateInteraction(24)
        ..finishInteractionSession();
      expect(controller.shownPreviews.single.startFrame, 6);

      controller.landed();
      expect(controller.shownPreviews, isEmpty);
    });

    test("scrolls no further than what there is", () {
      final controller = timelineController()
        ..setExtent(horizontal: 300, vertical: 0)
        ..panBy(dx: 500, dy: 500, animate: false);

      expect(controller.horizontalOffset, 300);
      expect(controller.verticalOffset, 0);
    });

    test("cancelInteraction clears previews without returning values", () {
      final controller = timelineController()
        ..startInteractionSession(
          previews: [previewCue("cue").move(startFrame: 4, endFrame: 9)],
        )
        ..cancelInteraction();

      expect(firstTimelinePreview(controller), isNull);
      expect(controller.finishInteractionSession(), isEmpty);
    });
  });
}
