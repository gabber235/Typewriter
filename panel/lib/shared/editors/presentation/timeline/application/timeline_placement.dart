import "package:typewriter_panel/typewriter_panel.dart";

/// Converts lane assignments into pixel geometry and visible elements.
///
/// This is the boundary between frame based application state and Flutter
/// rendering. It computes track backgrounds, content extents, nested offsets,
/// and overscan culling. It does not create widgets or own scrolling state.
class TimelinePlacementEngine {
  const TimelinePlacementEngine();

  TimelinePlacementResult build({
    required TimelineLayoutResult layout,
    required TimelineViewport viewport,
    required TimelineStyle style,
  }) {
    final tracks = _buildTrackGeometry(layout, style);
    final maxFrame = _maxEndFrame(layout);
    final contentWidth =
        (maxFrame + style.trailingFrames + 1) * viewport.pixelsPerFrame;
    final contentHeight = tracks.lastOrNull?.bottom ?? 0;

    var visibleElements = <TimelinePlacedElement>[];
    final visibleBounds = viewport.visibleBounds;

    for (var index = 0; index < layout.tracks.length; index++) {
      final trackLayout = layout.tracks[index];
      final trackGeometry = tracks[index];
      if (!trackGeometry.isVisible(viewport)) {
        continue;
      }
      for (final placement in trackLayout.placements) {
        _collectVisibleElements(
          placement: placement,
          visibleElements: visibleElements,
          viewport: viewport,
          style: style,
          visibleBounds: visibleBounds,
          trackGeometry: trackGeometry,
        );
      }
    }

    visibleElements = _withRoom(visibleElements);

    return TimelinePlacementResult(
      tracks: tracks,
      visibleElements: visibleElements,
      contentWidth: contentWidth,
      contentHeight: contentHeight,
    );
  }

  /// Tells every one of [elements] how far the next in its lane is.
  List<TimelinePlacedElement> _withRoom(List<TimelinePlacedElement> elements) {
    final lanes = groupBy(elements, (it) => (it.trackId, it.laneIndex));
    final room = Map<TimelinePlacedElement, double>.identity();
    for (final lane in lanes.values) {
      final ordered = lane.sortedBy<num>((it) => it.rect.left);
      for (final (index, placed) in ordered.indexed) {
        final next = ordered.elementAtOrNull(index + 1);
        if (next != null) room[placed] = next.rect.left - placed.rect.right;
      }
    }
    return [for (final placed in elements) placed.withRoom(room[placed])];
  }

  List<TimelineTrackGeometry> _buildTrackGeometry(
    TimelineLayoutResult layout,
    TimelineStyle style,
  ) {
    var nextTop = 0.0;
    final tracks = <TimelineTrackGeometry>[];
    for (var index = 0; index < layout.tracks.length; index++) {
      final trackLayout = layout.tracks[index];
      assert(trackLayout.laneCount >= 0);
      final laneCount = trackLayout.laneCount;
      final laneAreaHeight = _laneHeight(style: style, laneCount: laneCount);
      final trackHeight = style.trackPadding * 2 + laneAreaHeight;

      tracks.add(
        TimelineTrackGeometry(
          track: trackLayout.track,
          top: nextTop,
          height: trackHeight,
          backgroundColor: index.isEven
              ? style.palette.trackBackground
              : style.palette.trackAltBackground,
        ),
      );

      nextTop += trackHeight;
    }
    return tracks;
  }

  void _collectVisibleElements({
    required TimelineTrackBlockPlacement placement,
    required List<TimelinePlacedElement> visibleElements,
    required TimelineViewport viewport,
    required TimelineStyle style,
    required Rect visibleBounds,
    required TimelineTrackGeometry trackGeometry,
    int laneOffset = 0,
    int frameOffset = 0,
  }) {
    final laneIndex = laneOffset + placement.lane;
    assert(laneIndex >= 0);
    assert(placement.height > 0);

    if (!_isFrameVisible(placement.element, frameOffset, viewport)) {
      return;
    }

    final rect = _rectForPlacement(
      placement: placement,
      laneIndex: laneIndex,
      frameOffset: frameOffset,
      trackTop: trackGeometry.top,
      viewport: viewport,
      style: style,
    );

    final childrenRect = _rectForChildren(
      placement: placement,
      parentRect: rect,
      style: style,
    );

    if (rect.overlaps(visibleBounds) ||
        (childrenRect?.overlaps(visibleBounds) ?? false)) {
      visibleElements.add(
        TimelinePlacedElement(
          trackId: placement.trackId,
          element: placement.element,
          laneIndex: laneIndex,
          rect: rect,
          childrenRect: childrenRect,
          previewState: placement.previewState,
          shownFrom: clampDouble(
            viewport.horizontalOffset - rect.left,
            0,
            rect.width,
          ),
        ),
      );
    }

    for (final child in placement.children) {
      _collectVisibleElements(
        placement: child,
        visibleElements: visibleElements,
        viewport: viewport,
        style: style,
        visibleBounds: visibleBounds,
        trackGeometry: trackGeometry,
        laneOffset: laneIndex + 1,
        frameOffset: frameOffset + placement.element.startFrame,
      );
    }
  }

  Rect _rectForPlacement({
    required TimelineTrackBlockPlacement placement,
    required int laneIndex,
    required int frameOffset,
    required double trackTop,
    required TimelineViewport viewport,
    required TimelineStyle style,
  }) {
    final element = placement.element;
    final y =
        trackTop +
        style.trackPadding +
        laneIndex * (style.laneHeight + style.laneGap);

    final height = _laneHeight(style: style, laneCount: 1);

    if (element is TimelineKeyframe) {
      final x =
          viewport.frameCenterToPixel(frameOffset + element.frame) -
          style.keyframeWidth / 2;
      return Rect.fromLTWH(x, y, style.keyframeWidth, height);
    }

    final startX = viewport.frameToPixel(frameOffset + element.startFrame);
    final endX = viewport.frameToPixel(frameOffset + element.endFrame + 1);
    final width = max(style.minSegmentWidth, endX - startX);

    return Rect.fromLTWH(startX, y, width, height);
  }

  Rect? _rectForChildren({
    required TimelineTrackBlockPlacement placement,
    required Rect parentRect,
    required TimelineStyle style,
  }) {
    if (placement.children.isEmpty) return null;

    assert(placement.height > 1);
    final laneHeight =
        _laneHeight(style: style, laneCount: placement.height) +
        style.laneGap / 2;
    final parentHeight = parentRect.height;
    return Rect.fromLTWH(
      parentRect.left,
      parentRect.top + parentHeight / 2,
      parentRect.width,
      laneHeight - parentHeight / 2,
    );
  }

  bool _isFrameVisible(
    TimelineElement element,
    int frameOffset,
    TimelineViewport viewport,
  ) {
    if (viewport.visibleStartFrame > frameOffset + element.endFrame) {
      return false;
    }
    if (viewport.visibleEndFrame < frameOffset + element.startFrame) {
      return false;
    }
    return true;
  }

  int _maxEndFrame(TimelineLayoutResult layout) {
    return layout.tracks.map(_maxEndFrameInTrack).maxOrNull ?? 0;
  }

  int _maxEndFrameInTrack(TimelineTrackLayout track) {
    return track.placements
            .map((placement) => placement.element.endFrame)
            .maxOrNull ??
        0;
  }

  double _laneHeight({required TimelineStyle style, required int laneCount}) {
    final safeLaneCount = max(0, laneCount);
    final gaps = max(0, safeLaneCount - 1);
    return safeLaneCount * style.laneHeight + gaps * style.laneGap;
  }
}

/// Render geometry and visible element projections for one viewport.
class TimelinePlacementResult {
  TimelinePlacementResult({
    required this.tracks,
    required this.visibleElements,
    required this.contentWidth,
    required this.contentHeight,
  }) {
    placementById = {
      for (final element in visibleElements) element.element.id: element,
    };
  }

  final List<TimelineTrackGeometry> tracks;
  final List<TimelinePlacedElement> visibleElements;
  final double contentWidth;
  final double contentHeight;

  late final Map<TimelineIdentifier, TimelinePlacedElement> placementById;
}

/// Vertical geometry and alternating background for one timeline track.
class TimelineTrackGeometry {
  const TimelineTrackGeometry({
    required this.track,
    required this.top,
    required this.height,
    required this.backgroundColor,
  });

  final TimelineTrack track;
  final double top;
  final double height;
  final Color backgroundColor;

  double get bottom => top + height;

  bool isVisible(TimelineViewport viewport) {
    final visibleBounds = viewport.visibleBounds;
    if (top > visibleBounds.bottom) return false;
    if (bottom < visibleBounds.top) return false;
    return true;
  }
}
