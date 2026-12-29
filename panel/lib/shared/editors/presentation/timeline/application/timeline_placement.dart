import "package:typewriter_panel/typewriter_panel.dart";

/// Converts lane assignments into pixel geometry and visible elements.
///
/// This is the boundary between frame based application state and Flutter
/// rendering. It computes track backgrounds, content extents, nested offsets,
/// and overscan culling. It does not create widgets or own scrolling state.
/// With a [TimelineMotion] everything is where the motion has it now, instead
/// of where the layout wants it.
class TimelinePlacementEngine {
  const TimelinePlacementEngine();

  TimelinePlacementResult build({
    required TimelineLayoutResult layout,
    required TimelineViewport viewport,
    required TimelineStyle style,
    TimelineMotion? motion,
  }) {
    final poses = motion?.tracks ?? _tracksAtRest(layout, style);
    final tracks = [
      for (final (index, pose) in poses.indexed)
        TimelineTrackGeometry(
          track: pose.layout.track,
          top: pose.top,
          height: pose.height,
          // What only would come to stand there is not there yet.
          shown: pose.shown * (pose.layout.track.arrives ? 0.5 : 1),
          backgroundColor: index.isEven
              ? style.palette.trackBackground
              : style.palette.trackAltBackground,
        ),
    ];
    final maxFrame = _maxEndFrame(layout);
    final contentWidth =
        (maxFrame + style.trailingFrames + 1) * viewport.pixelsPerFrame;
    final contentHeight = layout.tracks
        .map((track) => style.trackHeight(track.laneCount))
        .sum;

    var visibleElements = <TimelinePlacedElement>[];
    final visibleBounds = viewport.visibleBounds;

    for (final (index, pose) in poses.indexed) {
      final trackGeometry = tracks[index];
      if (!trackGeometry.isVisible(viewport)) {
        continue;
      }
      for (final placement in [
        ...?motion?.leaving(pose.layout),
        ...pose.layout.placements,
      ]) {
        _collectVisibleElements(
          placement: placement,
          visibleElements: visibleElements,
          viewport: viewport,
          style: style,
          visibleBounds: visibleBounds,
          trackGeometry: trackGeometry,
          motion: motion,
        );
      }
    }

    // What a person holds is above what makes room for it.
    visibleElements = [
      ..._amongOthers(visibleElements)
          .sortedBy<num>((it) => it.isPreview ? 1 : 0),
    ];

    return TimelinePlacementResult(
      tracks: tracks,
      visibleElements: visibleElements,
      contentWidth: contentWidth,
      contentHeight: contentHeight,
    );
  }

  /// Tells every one of [elements] what is before and after it in its lane.
  List<TimelinePlacedElement> _amongOthers(
    List<TimelinePlacedElement> elements,
  ) {
    final lanes = groupBy(elements, (it) => (it.trackId, it.laneIndex));
    final among = Map<TimelinePlacedElement, TimelinePlacedElement>.identity();
    for (final lane in lanes.values) {
      final ordered = lane.sortedBy<num>((it) => it.rect.left);
      for (final (index, placed) in ordered.indexed) {
        among[placed] = placed.between(
          index == 0 ? null : ordered[index - 1],
          ordered.elementAtOrNull(index + 1),
        );
      }
    }
    return [for (final placed in elements) among[placed]!];
  }

  List<TimelineTrackPose> _tracksAtRest(
    TimelineLayoutResult layout,
    TimelineStyle style,
  ) {
    var top = 0.0;
    return [
      for (final track in layout.tracks)
        () {
          final height = style.trackHeight(track.laneCount);
          final pose = TimelineTrackPose(
            layout: track,
            top: top,
            height: height,
          );
          top += height;
          return pose;
        }(),
    ];
  }

  void _collectVisibleElements({
    required TimelineTrackBlockPlacement placement,
    required List<TimelinePlacedElement> visibleElements,
    required TimelineViewport viewport,
    required TimelineStyle style,
    required Rect visibleBounds,
    required TimelineTrackGeometry trackGeometry,
    required TimelineMotion? motion,
    int laneOffset = 0,
    int frameOffset = 0,
    double laneAt = 0,
    double frameAt = 0,
  }) {
    final laneIndex = laneOffset + placement.lane;
    assert(laneIndex >= 0);
    assert(placement.height > 0);

    final resting = TimelinePose.atRest(placement);
    final pose = motion?.poseOf(placement) ?? resting;
    if (!_isFrameVisible(pose, frameAt, viewport)) {
      return;
    }

    final rect = _rectForPlacement(
      element: placement.element,
      pose: pose,
      laneAt: laneAt,
      frameAt: frameAt,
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
          frames: (
            frameOffset + placement.element.startFrame,
            frameOffset + placement.element.endFrame,
          ),
          shown: pose.shown * trackGeometry.shown,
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
        motion: motion,
        laneOffset: laneIndex + 1,
        frameOffset: frameOffset + placement.element.startFrame,
        laneAt: laneAt + pose.lane + 1,
        frameAt: frameAt + pose.start,
      );
    }
  }

  Rect _rectForPlacement({
    required TimelineElement element,
    required TimelinePose pose,
    required double laneAt,
    required double frameAt,
    required double trackTop,
    required TimelineViewport viewport,
    required TimelineStyle style,
  }) {
    final y =
        trackTop +
        style.trackPadding +
        (laneAt + pose.lane) * (style.laneHeight + style.laneGap);

    if (element is TimelineKeyframe) {
      final x =
          viewport.frameCenterToPixel(frameAt + pose.start) -
          style.keyframeWidth / 2;
      return Rect.fromLTWH(x, y, style.keyframeWidth, style.laneHeight);
    }

    final startX = viewport.frameToPixel(frameAt + pose.start);
    final endX = viewport.frameToPixel(frameAt + pose.end + 1);
    final width = max(style.minSegmentWidth, endX - startX);

    return Rect.fromLTWH(startX, y, width, style.laneHeight);
  }

  Rect? _rectForChildren({
    required TimelineTrackBlockPlacement placement,
    required Rect parentRect,
    required TimelineStyle style,
  }) {
    if (placement.children.isEmpty) return null;

    assert(placement.height > 1);
    final laneHeight = style.lanesHeight(placement.height) + style.laneGap / 2;
    final parentHeight = parentRect.height;
    return Rect.fromLTWH(
      parentRect.left,
      parentRect.top + parentHeight / 2,
      parentRect.width,
      laneHeight - parentHeight / 2,
    );
  }

  bool _isFrameVisible(
    TimelinePose pose,
    double frameAt,
    TimelineViewport viewport,
  ) =>
      viewport.visibleStartFrame <= frameAt + pose.end &&
      viewport.visibleEndFrame >= frameAt + pose.start;

  int _maxEndFrame(TimelineLayoutResult layout) {
    return layout.tracks.map(_maxEndFrameInTrack).maxOrNull ?? 0;
  }

  int _maxEndFrameInTrack(TimelineTrackLayout track) {
    return track.placements
            .map((placement) => placement.element.endFrame)
            .maxOrNull ??
        0;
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
    this.shown = 1,
  });

  final TimelineTrack track;
  final double top;
  final double height;
  final Color backgroundColor;

  /// How far it came in, from 0 to 1.
  final double shown;

  double get bottom => top + height;

  bool isVisible(TimelineViewport viewport) {
    final visibleBounds = viewport.visibleBounds;
    if (top > visibleBounds.bottom) return false;
    if (bottom < visibleBounds.top) return false;
    return true;
  }
}
