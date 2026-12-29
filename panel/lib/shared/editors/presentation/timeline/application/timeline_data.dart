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

  MoveTimelinePreview? movePreview(TimelineIdentifier id) {
    final element = elementsById[id];
    if (element == null) return null;

    final parentId = element.parentId;
    final parentElement = parentId == null ? null : elementsById[parentId];

    final endConstraint = parentElement != null
        ? FrameConstraint.exact(parentElement.frameDuration)
        : const FrameConstraint.infinite();

    return MoveTimelinePreview(
      id: id,
      startFrame: element.startFrame,
      endFrame: element.endFrame,
      frameRange: FrameRange(FrameConstraint.infinite(), endConstraint),
    );
  }

  ResizeStartTimelinePreview? resizeStartPreview(TimelineIdentifier id) {
    final element = elementsById[id];
    if (element == null) return null;
    if (element is! TimelineSegment) return null;
    final lastChildEndFrame = element.children.map((e) => e.endFrame).maxOrNull;

    final endConstraint = lastChildEndFrame != null
        ? FrameConstraint.exact(
            element.startFrame + element.frameDuration - lastChildEndFrame,
          )
        : FrameConstraint.exact(element.endFrame);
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
  const TimelineElement({
    required this.id,
    required this.color,
    required this.parentId,
  });
  final TimelineIdentifier id;
  final Color color;

  final TimelineIdentifier? parentId;

  TimelineElementBuilder get builder;

  int get startFrame;
  int get endFrame;

  bool get hasChildren;

  int get frameDuration => endFrame - startFrame;

  TimelineElement applyPreview(TimelinePreview? preview);
}

/// A resizable interval whose children are constrained to its duration.
class TimelineSegment extends TimelineElement {
  TimelineSegment({
    required this.startFrame,
    required this.endFrame,
    required this.builder,
    required this.children,
    required super.id,
    required super.color,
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
  TimelineElement applyPreview(TimelinePreview? preview) {
    if (preview == null) return this;
    return TimelineSegment(
      id: id,
      parentId: parentId,
      startFrame: preview.startFrame,
      endFrame: preview.endFrame,
      builder: builder,
      children: children,
      color: color,
    );
  }
}

/// A point cue that can move but cannot be resized.
class TimelineKeyframe extends TimelineElement {
  const TimelineKeyframe({
    required this.frame,
    required this.builder,
    required super.id,
    required super.color,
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
  TimelineElement applyPreview(TimelinePreview? preview) {
    if (preview == null) return this;
    return TimelineKeyframe(
      id: id,
      parentId: parentId,
      frame: preview.startFrame,
      builder: builder,
      color: color,
    );
  }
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

/// A visible element with pixel geometry derived from layout and viewport state.
class TimelinePlacedElement {
  const TimelinePlacedElement({
    required this.trackId,
    required this.element,
    required this.laneIndex,
    required this.rect,
    required this.previewState,
    required this.frames,
    this.childrenRect,
    this.roomAfter = double.infinity,
    this.joinsBefore = false,
    this.joinsAfter = false,
    this.shownFrom = 0,
    this.shown = 1,
  });

  final TimelineIdentifier trackId;
  final TimelineElement element;
  final int laneIndex;
  final Rect rect;
  final Rect? childrenRect;
  final TimelinePreviewState previewState;

  /// The first and the last frame it covers on the whole timeline.
  final (int, int) frames;

  /// How far it came in, from 0 to 1.
  final double shown;

  /// The free pixels between its end and the next element in its lane.
  final double roomAfter;

  /// Whether a segment ends right before it, without a frame between them.
  final bool joinsBefore;

  /// Whether a segment starts right after it.
  final bool joinsAfter;

  /// How far into it the visible part begins, when it is scrolled half away.
  final double shownFrom;

  /// This between the elements [before] and [after] it in its lane.
  TimelinePlacedElement between(
    TimelinePlacedElement? before,
    TimelinePlacedElement? after,
  ) => TimelinePlacedElement(
    trackId: trackId,
    element: element,
    laneIndex: laneIndex,
    rect: rect,
    previewState: previewState,
    childrenRect: childrenRect,
    roomAfter: after == null ? roomAfter : after.rect.left - rect.right,
    joinsBefore: before?._joins(this) ?? false,
    joinsAfter: after != null && _joins(after),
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
    required this.snappingFor,
    required this.resolveResize,
    required this.neighbourOf,
  });

  final TimelinePlacedElement placed;
  final TimelineStyle style;
  final TimelineController controller;
  final Future<void> Function() onCommitPreview;
  final MoveTimelinePreview? Function(TimelineIdentifier id) resolveMovePreview;
  final TimelineResize? Function(TimelineEdge edge) resolveResize;

  /// What pulls the element with this id while a person drags it.
  final TimelineSnapping Function(TimelineIdentifier id) snappingFor;

  /// The edge that another one touches.
  final TimelineEdge? Function(TimelineEdge edge) neighbourOf;

  TimelineElement get element => placed.element;
  bool get isPreview => placed.isPreview;
  bool get isPrimaryPreview => placed.isPrimaryPreview;
}
