import "package:typewriter_panel/typewriter_panel.dart";

@immutable
/// Immutable coordinate conversion and overscan state for the timeline plane.
///
/// Frame to pixel conversion returns content coordinates. [pixelToFrame]
/// accepts a viewport local pixel and adds [horizontalOffset]. [visibleBounds]
/// expands content bounds to retain nearby elements during scrolling.
class TimelineViewport {
  const TimelineViewport({
    required this.headerWidth,
    required this.planeWidth,
    required this.planeHeight,
    required this.horizontalOffset,
    required this.verticalOffset,
    required this.pixelsPerFrame,
    this.overscanFrames = 40,
    this.overscanExtent = 200,
  });

  final double headerWidth;
  final double planeWidth;
  final double planeHeight;
  final double horizontalOffset;
  final double verticalOffset;
  final double pixelsPerFrame;
  final int overscanFrames;
  final double overscanExtent;

  int get visibleStartFrame {
    final frame = (horizontalOffset / pixelsPerFrame).floor() - overscanFrames;
    return max(0, frame);
  }

  int get visibleEndFrame {
    final frame = ((horizontalOffset + planeWidth) / pixelsPerFrame).ceil();
    return max(visibleStartFrame, frame + overscanFrames);
  }

  /// Takes a part of a frame too, for what is on its way.
  double frameToPixel(num frame) {
    return frame * pixelsPerFrame;
  }

  double frameCenterToPixel(num frame) {
    return frameToPixel(frame) + pixelsPerFrame / 2;
  }

  Rect get visibleBounds {
    return Rect.fromLTRB(
      frameToPixel(visibleStartFrame),
      verticalOffset - overscanExtent,
      frameToPixel(visibleEndFrame),
      verticalOffset + planeHeight + overscanExtent,
    );
  }
}
