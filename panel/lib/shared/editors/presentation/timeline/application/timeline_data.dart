import "package:typewriter_panel/typewriter_panel.dart";

/// Canonical input for one timeline view and indexes used during interaction.
///
/// Callers build this projection from editor data. The timeline never owns the
/// source document. The constructor recursively indexes nested segment
/// children, allowing selection and resize resolution to use stable IDs while
/// preserving the track and parent relationships needed for constraints.
class TimelineData {
  TimelineData({required this.tracks}) {
    void collect(TimelineElement element, TimelineIdentifier trackId) {
      elementsById[element.id] = element;
      trackByElementId[element.id] = trackId;
      if (element case TimelineSegment(:final children)) {
        for (final child in children) {
          collect(child, trackId);
        }
      }
    }

    for (final track in tracks) {
      for (final element in track.elements) {
        collect(element, track.id);
      }
    }
  }
  final List<TimelineTrack> tracks;

  final Map<TimelineIdentifier, TimelineElement> elementsById = {};
  final Map<TimelineIdentifier, TimelineIdentifier> trackByElementId = {};

  /// The track [id] is or stands on.
  TimelineIdentifier? trackOf(TimelineIdentifier id) =>
      trackByElementId[id] ??
      tracks.firstWhereOrNull((track) => track.id == id)?.id;

  /// Moves the element [id] within its owner, or [into] another one where it
  /// keeps its place on the whole timeline. Null when it does not fit there.
  MoveTimelinePreview? movePreview(
    TimelineIdentifier id, {
    TimelineIdentifier? into,
  }) {
    final element = elementsById[id];
    if (element == null) return null;
    final owner = elementsById[into ?? element.parentId];
    if (into == null) {
      return MoveTimelinePreview(
        id: id,
        startFrame: element.startFrame,
        endFrame: element.endFrame,
        frameRange: _within(owner),
      );
    }
    if (owner != null && owner.frameDuration < element.frameDuration) {
      return null;
    }
    final shift = offsetOf(element) - (owner == null ? 0 : _firstOf(owner));
    final start = clampDouble(
      (element.startFrame + shift).toDouble(),
      0,
      owner == null
          ? double.infinity
          : (owner.frameDuration - element.frameDuration).toDouble(),
    ).toInt();
    return MoveTimelinePreview(
      id: id,
      into: into,
      startFrame: start,
      endFrame: start + element.frameDuration,
      originalStartFrame: element.startFrame + shift,
      originalEndFrame: element.endFrame + shift,
      frameRange: _within(owner),
    );
  }

  FrameRange _within(TimelineElement? owner) => FrameRange(
    const FrameConstraint.infinite(),
    owner == null
        ? const FrameConstraint.infinite()
        : FrameConstraint.exact(owner.frameDuration),
  );

  int _firstOf(TimelineElement element) =>
      offsetOf(element) + element.startFrame;

  /// Where the frames of [element] start to count on the whole timeline.
  int offsetOf(TimelineElement element) =>
      switch (elementsById[element.parentId]) {
        final parent? => _firstOf(parent),
        null => 0,
      };

  /// Where the frames of [preview] start to count, also in a new owner.
  int offsetOfPreview(TimelinePreview preview) =>
      switch ((preview.into, elementsById[preview.id])) {
        (final into?, _) => switch (elementsById[into]) {
          final owner? => _firstOf(owner),
          null => 0,
        },
        (null, final element?) => offsetOf(element),
        (null, null) => 0,
      };

  /// The tracks and the segments that reach over all frames of [preview], from
  /// top to bottom.
  Iterable<TimelineIdentifier> ownersAround(TimelinePreview preview) {
    final offset = offsetOfPreview(preview);
    final (first, last) = (
      offset + preview.startFrame,
      offset + preview.endFrame,
    );
    Iterable<TimelineIdentifier> within(
      Iterable<TimelineElement> elements,
      int offset,
    ) sync* {
      for (final segment in elements.whereType<TimelineSegment>()) {
        final start = offset + segment.startFrame;
        if (start > first || offset + segment.endFrame < last) continue;
        yield segment.id;
        yield* within(segment.children, start);
      }
    }

    return [
      for (final track in tracks) ...[track.id, ...within(track.elements, 0)],
    ];
  }

  /// Whether [id] is [other] or somewhere in it.
  bool isIn(TimelineIdentifier id, TimelineIdentifier other) =>
      id == other ||
      switch (elementsById[id]?.parentId) {
        final parent? => isIn(parent, other),
        null => false,
      };

  /// This with everything that [previews] take to another owner there.
  TimelineData moved(Iterable<TimelinePreview> previews) {
    final moves = [
      for (final preview in previews)
        if (preview.into != null && elementsById.containsKey(preview.id))
          preview,
    ];
    if (moves.isEmpty) return this;
    List<TimelineElement> within(
      TimelineIdentifier owner,
      List<TimelineElement> elements,
    ) => [
      for (final element in elements)
        if (moves.none((move) => move.id == element.id))
          if (element is TimelineSegment)
            element.holding(within(element.id, element.children))
          else
            element,
      for (final move in moves)
        if (move.into == owner)
          elementsById[move.id]!.placedIn(
            elementsById.containsKey(owner) ? owner : null,
            move.startFrame,
            move.endFrame,
          ),
    ];
    return TimelineData(
      tracks: [
        for (final track in tracks)
          TimelineTrack(
            id: track.id,
            header: track.header,
            elements: within(track.id, track.elements),
          ),
      ],
    );
  }

  ResizeStartTimelinePreview? resizeStartPreview(TimelineIdentifier id) {
    final element = elementsById[id];
    if (element == null) return null;
    if (element is! TimelineSegment) return null;
    // What it holds stays where it is, so it can start no later than that.
    final firstHeld = element.children.map((e) => e.startFrame).minOrNull;
    final endConstraint = FrameConstraint.exact(
      firstHeld == null ? element.endFrame : element.startFrame + firstHeld,
    );
    return ResizeStartTimelinePreview(
      id: element.id,
      startFrame: element.startFrame,
      endFrame: element.endFrame,
      startFrameRange: FrameRange(
        const FrameConstraint.infinite(),
        endConstraint,
      ),
    );
  }

  ResizeEndTimelinePreview? resizeEndPreview(TimelineIdentifier id) {
    final element = elementsById[id];
    if (element == null) return null;
    if (element is! TimelineSegment) return null;

    final parentId = element.parentId;
    final parentElement = parentId == null ? null : elementsById[parentId];

    final lastChildEndFrame = element.children.map((e) => e.endFrame).maxOrNull;

    final startConstraint = lastChildEndFrame != null
        ? FrameConstraint.exact(element.startFrame + lastChildEndFrame)
        : FrameConstraint.exact(element.startFrame);

    final endConstraint = parentElement != null
        ? FrameConstraint.exact(parentElement.frameDuration)
        : const FrameConstraint.infinite();

    return ResizeEndTimelinePreview(
      id: element.id,
      startFrame: element.startFrame,
      endFrame: element.endFrame,
      endFrameRange: FrameRange(startConstraint, endConstraint),
    );
  }
}

/// Stable identity shared by timeline projections, focus, and commit payloads.
class TimelineIdentifier {
  const TimelineIdentifier(this.id);

  final String id;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TimelineIdentifier && id == other.id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return id;
  }
}

/// One independently labelled row containing top level timeline elements.
///
/// [header] is a presentation callback. [elements] is the immutable projection
/// consumed by layout; edits are reported through the enclosing [Timeline].
class TimelineTrack {
  TimelineTrack({
    required this.id,
    required this.header,
    required this.elements,
    this.arrives = false,
  });

  /// Whether a person still holds it, and it would only come to stand here.
  final bool arrives;

  final TimelineIdentifier id;
  final WidgetBuilder header;
  final List<TimelineElement> elements;
}

/// Builds one timeline element from its projected geometry and interaction data.
///
/// The timeline owns placement and gesture state. Builders render the supplied
/// projection and must not mutate timeline state directly.
typedef TimelineElementBuilder = Widget Function(
  BuildContext context,
  TimelineElementBuildData data,
);

/// A frame positioned item rendered by a caller supplied builder.
///
/// Segments occupy an inclusive frame range and may contain nested items.
/// Keyframes are points represented by equal start and end frames. Preview
/// application returns a new element, leaving the caller's source projection
/// unchanged until its commit callback succeeds.
sealed class TimelineElement {
  const TimelineElement({required this.id, required this.parentId});
  final TimelineIdentifier id;

  final TimelineIdentifier? parentId;

  TimelineElementBuilder get builder;

  int get startFrame;
  int get endFrame;

  bool get hasChildren;

  int get frameDuration => endFrame - startFrame;

  TimelineElement applyPreview(TimelinePreview? preview);

  /// This at other frames, in the segment [parentId] or on the track itself.
  TimelineElement placedIn(
    TimelineIdentifier? parentId,
    int startFrame,
    int endFrame,
  );
}

/// A resizable interval whose children are constrained to its duration.
class TimelineSegment extends TimelineElement {
  TimelineSegment({
    required this.startFrame,
    required this.endFrame,
    required this.builder,
    required this.children,
    required super.id,
    required super.parentId,
  }) : assert(startFrame >= 0),
       assert(endFrame >= 0),
       assert(endFrame >= startFrame),
       assert(
         children.none((element) => element.endFrame > (endFrame - startFrame)),
       );

  @override
  final int startFrame;
  @override
  final int endFrame;
  @override
  final TimelineElementBuilder builder;
  final List<TimelineElement> children;

  @override
  bool get hasChildren => children.isNotEmpty;

  @override
  TimelineElement applyPreview(TimelinePreview? preview) => preview == null
      ? this
      : _with(
          parentId: parentId,
          startFrame: preview.startFrame,
          endFrame: preview.endFrame,
          children: heldUnder(preview),
        );

  /// What it holds while [preview] changes it. A new start leaves that in its
  /// place, so it counts from there.
  List<TimelineElement> heldUnder(TimelinePreview? preview) {
    if (preview is! ResizeStartTimelinePreview) return children;
    final later = preview.startFrame - startFrame;
    return [
      for (final child in children)
        child.placedIn(id, child.startFrame - later, child.endFrame - later),
    ];
  }

  @override
  TimelineSegment placedIn(
    TimelineIdentifier? parentId,
    int startFrame,
    int endFrame,
  ) => _with(
    parentId: parentId,
    startFrame: startFrame,
    endFrame: endFrame,
    children: children,
  );

  TimelineSegment holding(List<TimelineElement> children) => _with(
    parentId: parentId,
    startFrame: startFrame,
    endFrame: endFrame,
    children: children,
  );

  TimelineSegment _with({
    required TimelineIdentifier? parentId,
    required int startFrame,
    required int endFrame,
    required List<TimelineElement> children,
  }) => TimelineSegment(
    id: id,
    parentId: parentId,
    startFrame: startFrame,
    endFrame: endFrame,
    builder: builder,
    children: children,
  );
}

/// A point cue that can move but cannot be resized.
class TimelineKeyframe extends TimelineElement {
  const TimelineKeyframe({
    required this.frame,
    required this.builder,
    required super.id,
    required super.parentId,
  }) : assert(frame >= 0);

  final int frame;
  @override
  final TimelineElementBuilder builder;

  @override
  int get startFrame => frame;
  @override
  int get endFrame => frame;

  @override
  bool get hasChildren => false;

  @override
  TimelineElement applyPreview(TimelinePreview? preview) => preview == null
      ? this
      : placedIn(parentId, preview.startFrame, preview.endFrame);

  @override
  TimelineKeyframe placedIn(
    TimelineIdentifier? parentId,
    int startFrame,
    int endFrame,
  ) => TimelineKeyframe(
    id: id,
    parentId: parentId,
    frame: startFrame,
    builder: builder,
  );
}

/// Layout input that retains an element's nested lane structure and preview state.
class TimelineTrackBlock {
  const TimelineTrackBlock({
    required this.trackId,
    required this.element,
    required this.previewState,
    required this.height,
    required this.children,
  });
  final TimelineIdentifier trackId;
  final TimelineElement element;
  final TimelinePreviewState previewState;
  final int height;
  final List<TimelineTrackBlockPlacement> children;
}

class TimelineTrackBlockPlacement {
  const TimelineTrackBlockPlacement({required this.block, required this.lane});
  final TimelineTrackBlock block;
  final int lane;
  TimelineIdentifier get trackId => block.trackId;
  TimelineElement get element => block.element;
  TimelinePreviewState get previewState => block.previewState;
  int get height => block.height;
  List<TimelineTrackBlockPlacement> get children => block.children;
}

/// What stands around an element that is placed.
class TimelineSurroundings {
  const TimelineSurroundings({
    this.roomAfter = double.infinity,
    this.joinsBefore = false,
    this.joinsAfter = false,
    this.startsOwner = false,
    this.endsOwner = false,
  });

  /// The free pixels between its end and the next element in its lane.
  final double roomAfter;

  /// Whether a segment ends right before it, without a frame between them.
  final bool joinsBefore;

  /// Whether a segment starts right after it.
  final bool joinsAfter;

  /// Whether it starts together with the segment that holds it.
  final bool startsOwner;

  /// Whether it ends together with the segment that holds it.
  final bool endsOwner;
}

/// A visible element with pixel geometry derived from layout and viewport state.
class TimelinePlacedElement {
  const TimelinePlacedElement({
    required this.trackId,
    required this.element,
    required this.laneIndex,
    required this.rect,
    required this.previewState,
    required this.frames,
    this.laneCount = 1,
    this.rowHeight = 0,
    this.around = const TimelineSurroundings(),
    this.shownFrom = 0,
    this.shown = 1,
  });

  final TimelineIdentifier trackId;
  final TimelineElement element;
  final int laneIndex;

  /// The lanes it takes, with those of everything in it.
  final int laneCount;
  final Rect rect;

  /// The height of its own lane, above that of what is in it.
  final double rowHeight;
  final TimelinePreviewState previewState;

  /// The first and the last frame it covers on the whole timeline.
  final (int, int) frames;

  /// How far it came in, from 0 to 1.
  final double shown;

  final TimelineSurroundings around;

  /// How far into it the visible part begins, when it is scrolled half away.
  final double shownFrom;

  /// This between the elements [before] and [after] it in its lane, in the
  /// segment [within] when it has an owner.
  TimelinePlacedElement between(
    TimelinePlacedElement? before,
    TimelinePlacedElement? after, {
    TimelinePlacedElement? within,
  }) => TimelinePlacedElement(
    trackId: trackId,
    element: element,
    laneIndex: laneIndex,
    laneCount: laneCount,
    rect: rect,
    rowHeight: rowHeight,
    previewState: previewState,
    around: TimelineSurroundings(
      roomAfter: after == null ? double.infinity : after.rect.left - rect.right,
      joinsBefore: before?._joins(this) ?? false,
      joinsAfter: after != null && _joins(after),
      startsOwner: within?.frames.$1 == frames.$1,
      endsOwner: within?.frames.$2 == frames.$2,
    ),
    shownFrom: shownFrom,
    frames: frames,
    shown: shown,
  );

  bool _joins(TimelinePlacedElement next) =>
      element is TimelineSegment &&
      next.element is TimelineSegment &&
      element.parentId == next.element.parentId &&
      frames.$2 + 1 == next.frames.$1;

  bool get isPreview => previewState != TimelinePreviewState.none;
  bool get isPrimaryPreview => previewState == TimelinePreviewState.active;
}

/// Visual relationship to the element currently being edited.
enum TimelinePreviewState { none, active, related }

/// Moves the element [id] into what is at [position] on the plane and can own
/// it. Null when nothing there can.
typedef TimelineMoveAt = MoveTimelinePreview? Function(
  TimelineIdentifier id,
  Offset position,
);

/// Context passed to an element builder at render time.
///
/// It exposes derived placement and interaction resolvers, not mutable source
/// data. Builders use the callbacks to start previews and send the resulting
/// values to the owner that can persist them.
class TimelineElementBuildData {
  const TimelineElementBuildData({
    required this.placed,
    required this.style,
    required this.controller,
    required this.onCommitPreview,
    required this.resolveMovePreview,
    required this.moveAt,
    required this.snappingFor,
    required this.resolveResize,
    required this.neighbourOf,
  });

  final TimelinePlacedElement placed;
  final TimelineStyle style;
  final TimelineController controller;
  final Future<void> Function() onCommitPreview;
  final MoveTimelinePreview? Function(TimelineIdentifier id) resolveMovePreview;
  final TimelineMoveAt moveAt;
  final TimelineResize? Function(TimelineEdge edge) resolveResize;

  /// What pulls the element with this id while a person drags it.
  final TimelineSnapping Function(TimelineIdentifier id) snappingFor;

  /// The edge that another one touches.
  final TimelineEdge? Function(TimelineEdge edge) neighbourOf;

  TimelineElement get element => placed.element;
  bool get isPreview => placed.isPreview;
  bool get isPrimaryPreview => placed.isPrimaryPreview;
}
