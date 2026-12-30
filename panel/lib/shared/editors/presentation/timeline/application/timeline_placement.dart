import "package:typewriter_panel/typewriter_panel.dart";

/// Converts lane assignments into pixel geometry and visible elements.
///
/// This is the boundary between frame based application state and Flutter
/// rendering. It computes track backgrounds, content extents, nested offsets,
/// and overscan culling. It does not create widgets or own scrolling state.
/// Tracks are normal, or as high as asked with a [TimelineSizeOf]. With a
/// [TimelineMotion] everything is where the motion has it now, instead of where
/// the layout wants it.
class TimelinePlacementEngine {
  const TimelinePlacementEngine();

  TimelinePlacementResult build({
    required TimelineLayoutResult layout,
    required TimelineViewport viewport,
    required TimelineStyle style,
    TimelineSizeOf? sizeOf,
    TimelineMotion? motion,
  }) {
    final stack = TimelineStack(layout, sizeOf ??= (_) => style.lanes.at(1));
    final poses = motion?.tracks ?? _tracksAtRest(stack, sizeOf);
    final tracks = [
      for (final (index, pose) in poses.indexed)
        TimelineTrackGeometry(
          track: pose.layout.track,
          top: pose.top,
          height: pose.height,
          rows: pose.rows,
          // What only would come to stand there is not there yet.
          shown: pose.shown * (pose.layout.track.arrives ? 0.5 : 1),
          backgroundColor: index.isEven
              ? style.palette.trackBackground
              : style.palette.trackAltBackground,
        ),
    ];
    final maxFrame = _maxEndFrame(layout);
    final held = _heldIn(layout);
    final contentWidth =
        (maxFrame + style.trailingFrames + 1) * viewport.pixelsPerFrame;

    var visibleElements = <TimelinePlacedElement>[];
    final visibleBounds = viewport.visibleBounds;

    for (final (index, pose) in poses.indexed) {
      final trackGeometry = tracks[index];
      final isVisible = trackGeometry.isVisible(viewport);
      for (final placement in [
        if (isVisible) ...?motion?.leaving(pose.layout),
        for (final placement in pose.layout.placements)
          if (isVisible || held.contains(placement.element.id)) placement,
      ]) {
        _collectVisibleElements(
          placement: placement,
          visibleElements: visibleElements,
          viewport: viewport,
          style: style,
          visibleBounds: visibleBounds,
          trackGeometry: trackGeometry,
          motion: motion,
          held: held,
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
      contentHeight: stack.height,
    );
  }

  /// What a person holds, with everything it lies in. It is there wherever the
  /// view goes, since the drag ends with the widget it began on.
  Set<TimelineIdentifier> _heldIn(TimelineLayoutResult layout) {
    final held = <TimelineIdentifier>{};
    for (final placement in layout.placementsById.values) {
      if (placement.previewState != TimelinePreviewState.active) continue;
      TimelineTrackBlockPlacement? within = placement;
      while (within != null && held.add(within.element.id)) {
        within = layout.placementsById[within.element.parentId];
      }
    }
    return held;
  }

  /// Tells every one of [elements] what is before and after it in its lane. One
  /// that holds others is in all of theirs.
  List<TimelinePlacedElement> _amongOthers(
    List<TimelinePlacedElement> elements,
  ) {
    final lanes = <(TimelineIdentifier, int), List<TimelinePlacedElement>>{};
    final byId = {for (final placed in elements) placed.element.id: placed};
    for (final placed in elements) {
      for (var lane = 0; lane < placed.laneCount; lane++) {
        lanes
            .putIfAbsent((placed.trackId, placed.laneIndex + lane), () => [])
            .add(placed);
      }
    }
    bool holds(TimelinePlacedElement outer, TimelinePlacedElement? inner) =>
        switch (byId[inner?.element.parentId]) {
          final owner? => identical(owner, outer) || holds(outer, owner),
          null => false,
        };
    final among = Map<TimelinePlacedElement, TimelinePlacedElement>.identity();
    for (final MapEntry(key: (_, lane), value: there) in lanes.entries) {
      final ordered = there.sortedBy<num>((it) => it.rect.left);
      for (final (index, placed) in ordered.indexed) {
        if (placed.laneIndex != lane) continue;
        among[placed] = placed.between(
          ordered.take(index).lastWhereOrNull((other) => !holds(other, placed)),
          ordered
              .skip(index + 1)
              .firstWhereOrNull((other) => !holds(other, placed)),
          within: byId[placed.element.parentId],
        );
      }
    }
    return [for (final placed in elements) among[placed]!];
  }

  List<TimelineTrackPose> _tracksAtRest(
    TimelineStack stack,
    TimelineSizeOf sizeOf,
  ) => [
    for (final track in stack.layout.tracks)
      TimelineTrackPose(
        layout: track,
        top: stack.topOf(track.track.id)!,
        height: stack.heightOf(track.track.id)!,
        rows: TimelineRows.of(track, sizeOf(track.track.id)),
      ),
  ];

  void _collectVisibleElements({
    required TimelineTrackBlockPlacement placement,
    required List<TimelinePlacedElement> visibleElements,
    required TimelineViewport viewport,
    required TimelineStyle style,
    required Rect visibleBounds,
    required TimelineTrackGeometry trackGeometry,
    required TimelineMotion? motion,
    required Set<TimelineIdentifier> held,
    int depth = 0,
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
    final isHeld = held.contains(placement.element.id);
    if (!isHeld && !_isFrameVisible(pose, frameAt, viewport)) {
      return;
    }

    final rowHeight =
        trackGeometry.rows.heightOf(laneAt + pose.lane) + pose.grown;
    final rect = _rectForPlacement(
      placement: placement,
      pose: pose,
      depth: depth,
      laneAt: laneAt,
      frameAt: frameAt,
      track: trackGeometry,
      viewport: viewport,
      style: style,
    );

    if (isHeld || rect.overlaps(visibleBounds)) {
      visibleElements.add(
        TimelinePlacedElement(
          trackId: placement.trackId,
          element: placement.element,
          laneIndex: laneIndex,
          laneCount: placement.height,
          rect: rect,
          rowHeight: rowHeight,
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

    for (final child in [
      ...?motion?.leavingOwner(placement),
      ...placement.children,
    ]) {
      _collectVisibleElements(
        placement: child,
        visibleElements: visibleElements,
        viewport: viewport,
        style: style,
        visibleBounds: visibleBounds,
        trackGeometry: trackGeometry,
        motion: motion,
        held: held,
        depth: depth + 1,
        laneOffset: laneIndex + 1,
        frameOffset: frameOffset + placement.element.startFrame,
        laneAt: laneAt + pose.lane + 1,
        frameAt: frameAt + pose.start,
      );
    }
  }

  /// A segment is as high as everything in it, with some of its own ground left
  /// below that.
  Rect _rectForPlacement({
    required TimelineTrackBlockPlacement placement,
    required TimelinePose pose,
    required int depth,
    required double laneAt,
    required double frameAt,
    required TimelineTrackGeometry track,
    required TimelineViewport viewport,
    required TimelineStyle style,
  }) {
    final rows = track.rows;
    final lane = laneAt + pose.lane;
    final y = track.top + rows.at(lane) - rows.size.inset * depth;
    final height = rows.heightOf(lane, pose.height) + pose.grown;

    if (placement.element is TimelineKeyframe) {
      final x =
          viewport.frameCenterToPixel(frameAt + pose.start) -
          style.keyframeWidth / 2;
      return Rect.fromLTWH(x, y, style.keyframeWidth, height);
    }

    final startX = viewport.frameToPixel(frameAt + pose.start);
    final endX = viewport.frameToPixel(frameAt + pose.end + 1);
    final width = max(style.minSegmentWidth, endX - startX);

    return Rect.fromLTWH(startX, y, width, height);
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

  /// What could own something at [position]: the segments there, from the inside
  /// out, and then their track.
  Iterable<TimelineIdentifier> ownersAt(Offset position) sync* {
    for (final placed in visibleElements.reversed) {
      if (placed.element is TimelineSegment && placed.rect.contains(position)) {
        yield placed.element.id;
      }
    }
    for (final track in tracks) {
      if (position.dy >= track.top && position.dy < track.bottom) {
        yield track.track.id;
      }
    }
  }
}

/// Vertical geometry and alternating background for one timeline track.
class TimelineTrackGeometry {
  const TimelineTrackGeometry({
    required this.track,
    required this.top,
    required this.height,
    required this.rows,
    required this.backgroundColor,
    this.shown = 1,
  });

  final TimelineTrack track;
  final double top;
  final double height;

  /// Where its lanes are now.
  final TimelineRows rows;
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
