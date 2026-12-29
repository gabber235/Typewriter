import "package:typewriter_panel/typewriter_panel.dart";

/// Requests one frame movement step for the active timeline edit mode.
class TimelineMoveIntent extends Intent {
  const TimelineMoveIntent({required this.direction});

  final TraversalDirection direction;
}

/// Requests one frame resize step for the active segment edge.
class TimelineResizeIntent extends Intent {
  const TimelineResizeIntent({required this.direction, this.both = false});

  final TraversalDirection direction;

  /// Whether the segment that the edge touches goes along.
  final bool both;
}

/// Requests the enclosing timeline to finish and delegate the current draft.
class TimelineCommitIntent extends Intent {
  const TimelineCommitIntent();
}
