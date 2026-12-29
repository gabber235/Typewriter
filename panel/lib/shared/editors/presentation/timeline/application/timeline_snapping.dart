import "package:typewriter_panel/typewriter_panel.dart";

/// A frame that something held came to rest on, which the timeline marks with
/// a line. A [moment] is the middle of its frame, anything else the start.
@immutable
class TimelineGuide {
  const TimelineGuide(this.frame, {this.moment = false});

  final int frame;
  final bool moment;

  @override
  bool operator ==(Object other) =>
      other is TimelineGuide && other.frame == frame && other.moment == moment;

  @override
  int get hashCode => Object.hash(frame, moment);
}

/// Pulls what a person holds to where something else begins or ends, and to
/// the steps of the ruler where nothing does.
///
/// A segment ends where the next one can begin, one frame after its last. So
/// two segments touch when the end of one and the start of the other are the
/// same place here.
class TimelineSnapping {
  TimelineSnapping(this.data, {required Set<TimelineIdentifier> held}) {
    void collect(TimelineElement element, int offset) {
      if (held.contains(element.id)) return;
      final start = offset + element.startFrame;
      final end = offset + element.endFrame;
      _moments.addAll([start, end]);
      _places.add(start);
      if (element case TimelineSegment(:final children)) {
        _places.add(end + 1);
        for (final child in children) {
          collect(child, start);
        }
      }
    }

    for (final track in data.tracks) {
      for (final element in track.elements) {
        collect(element, 0);
      }
    }
  }

  /// How near, in pixels, something has to come to be pulled.
  static const pull = 8.0;

  /// The ruler pulls less, since its steps are everywhere.
  static const rulerPull = 5.0;

  final TimelineData data;
  final _places = {0};
  final _moments = {0};

  /// The change of frames nearest to [wanted] at which one side of [previews]
  /// rests on something, or null when nothing is near. The ruler has a step
  /// every [rulerStep] frames.
  int? deltaFor(
    Iterable<TimelinePreview> previews,
    double wanted, {
    required double pixelsPerFrame,
    required int rulerStep,
  }) {
    int? best;
    var nearest = double.infinity;
    void consider(int side, int place, double reach) {
      final away = (place - side - wanted).abs() * pixelsPerFrame;
      if (away > reach || away >= nearest) return;
      nearest = away;
      best = place - side;
    }

    final sides = _sides(previews, original: true);
    for (final side in sides) {
      for (final place in side.moment ? _moments : _places) {
        consider(side.frame, place, pull);
      }
    }
    if (best != null) return best;
    for (final side in sides) {
      final step = ((side.frame + wanted) / rulerStep).round() * rulerStep;
      consider(side.frame, step, rulerPull);
    }
    return best;
  }

  /// Where the sides of [previews] rest on something now.
  Set<TimelineGuide> guidesFor(
    Iterable<TimelinePreview> previews, {
    required int rulerStep,
  }) => {
    for (final side in _sides(previews, original: false))
      if ((side.moment ? _moments : _places).contains(side.frame) ||
          side.frame % rulerStep == 0)
        side,
  };

  /// The sides of [previews] that move, on the whole timeline.
  List<TimelineGuide> _sides(
    Iterable<TimelinePreview> previews, {
    required bool original,
  }) => [
    for (final preview in previews)
      if (data.elementsById[preview.id] case final element?)
        ...() {
          final offset = data.offsetOfPreview(preview);
          final start =
              offset +
              (original ? preview.originalStartFrame : preview.startFrame);
          final end =
              offset +
              (original ? preview.originalEndFrame : preview.endFrame) +
              1;
          if (element is TimelineKeyframe) {
            return [TimelineGuide(start, moment: true)];
          }
          return [
            if (preview is! ResizeEndTimelinePreview) TimelineGuide(start),
            if (preview is! ResizeStartTimelinePreview) TimelineGuide(end),
          ];
        }(),
  ];
}
