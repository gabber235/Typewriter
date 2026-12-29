import "package:typewriter_panel/typewriter_panel.dart";

/// How quickly rows and segments glide to a new place, per second.
const _calm = 22.0;

/// How quickly what a person holds follows the hand. It only softens the step
/// from one frame to the next.
const _held = 60.0;

/// How quickly things come and go.
const _presence = 26.0;

/// A value on its way to [target], which it never passes.
class _Glide {
  _Glide(this.value, {this.pace = _calm}) : target = value;

  double value;
  double target;
  double pace;
  double _velocity = 0;

  static const _near = 0.002;

  bool get moves => value != target || _velocity != 0;

  void jump(double to) {
    value = target = to;
    _velocity = 0;
  }

  /// Follows a critically damped spring, exact for a step of any length.
  void tick(double seconds) {
    if (!moves) return;
    final away = value - target;
    final drive = _velocity + pace * away;
    final decay = exp(-pace * seconds);
    value = target + (away + drive * seconds) * decay;
    _velocity = (_velocity - pace * drive * seconds) * decay;
    if ((value - target).abs() < _near && _velocity.abs() < _near * pace) {
      jump(target);
    }
  }
}

class _MovingElement {
  _MovingElement(this.placement)
    : start = _Glide(placement.element.startFrame.toDouble()),
      end = _Glide(placement.element.endFrame.toDouble()),
      lane = _Glide(placement.lane.toDouble()),
      height = _Glide(placement.height.toDouble());

  TimelineTrackBlockPlacement placement;
  final _Glide start;
  final _Glide end;
  final _Glide lane;
  final _Glide height;
  final _Glide shown = _Glide(0, pace: _presence);

  List<_Glide> get glides => [start, end, lane, height, shown];
}

class _MovingTrack {
  _MovingTrack(this.layout, double top, double height)
    : top = _Glide(top),
      height = _Glide(height);

  TimelineTrackLayout layout;
  final _Glide top;
  final _Glide height;
  final _Glide shown = _Glide(0, pace: _presence);

  List<_Glide> get glides => [top, height, shown];
}

/// Where an element is now: its frames, its lane, how many lanes it takes and
/// how far it came in.
@immutable
class TimelinePose {
  const TimelinePose({
    required this.start,
    required this.end,
    required this.lane,
    this.height = 1,
    this.shown = 1,
  });

  TimelinePose.atRest(TimelineTrackBlockPlacement placement)
    : start = placement.element.startFrame.toDouble(),
      end = placement.element.endFrame.toDouble(),
      lane = placement.lane.toDouble(),
      height = placement.height.toDouble(),
      shown = 1;

  final double start;
  final double end;
  final double lane;
  final double height;
  final double shown;
}

/// Where a track is now.
@immutable
class TimelineTrackPose {
  const TimelineTrackPose({
    required this.layout,
    required this.top,
    required this.height,
    this.shown = 1,
  });

  final TimelineTrackLayout layout;
  final double top;
  final double height;
  final double shown;
}

/// The part of the ruler that is marked, on its way to [first] and [last].
@immutable
class TimelineSpan {
  const TimelineSpan({
    required this.first,
    required this.last,
    required this.start,
    required this.end,
    required this.shown,
  });

  final int first;
  final int last;

  /// Where it starts and ends now, in frames.
  final double start;
  final double end;
  final double shown;
}

/// Moves everything on a timeline from where it was to where the layout wants
/// it, so nothing appears, disappears or shifts at once.
///
/// It counts in frames and lanes. Scrolling and zooming change neither, so they
/// never lag behind the hand.
class TimelineMotion {
  final _elements = <TimelineIdentifier, _MovingElement>{};
  final _tracks = <TimelineIdentifier, _MovingTrack>{};
  final _guides = <TimelineGuide, _Glide>{};
  var _started = false;

  TimelineIdentifier? _spanOf;
  (int, int)? _span;
  final _spanStart = _Glide(0, pace: _held);
  final _spanEnd = _Glide(0, pace: _held);
  final _spanShown = _Glide(0, pace: _presence);

  Iterable<_Glide> get _glides => [
    for (final element in _elements.values) ...element.glides,
    for (final track in _tracks.values) ...track.glides,
    ..._guides.values,
    _spanStart,
    _spanEnd,
    _spanShown,
  ];

  bool get moves => _glides.any((glide) => glide.moves);

  /// Heads for [layout], whose tracks have the heights that [heightOf] tells,
  /// with [laneExtent] for a lane and [nestedInset] taken off for each owner.
  /// What it shows first is there at once, and so
  /// is all without [animate].
  void follow(
    TimelineLayoutResult layout, {
    required double Function(TimelineTrackLayout track) heightOf,
    required bool animate,
    double laneExtent = 1,
    double nestedInset = 0,
  }) {
    final nestedLane = 1 - nestedInset / laneExtent;
    final jumps = !_started || !animate;
    void head(_Glide glide, double to) =>
        jumps ? glide.jump(to) : glide.target = to;

    var top = 0.0;
    final tracks = <TimelineIdentifier>{};
    for (final track in layout.tracks) {
      final id = track.track.id;
      tracks.add(id);
      final height = heightOf(track);
      final moving = (_tracks[id] ??= _MovingTrack(
        track,
        top,
        jumps ? height : 0,
      ))..layout = track;
      head(moving.top, top);
      head(moving.height, height);
      head(moving.shown, 1);
      top += height;
    }
    for (final MapEntry(:key, value: track) in _tracks.entries) {
      if (tracks.contains(key)) continue;
      head(track.height, 0);
      head(track.shown, 0);
    }

    // What goes to another owner counts from there, and sets off from where it
    // was seen.
    final leftFrom = {
      for (final MapEntry(:key, value: placement)
          in layout.placementsById.entries)
        if (_elements[key]?.placement case final before?
            when before.element.parentId != placement.element.parentId ||
                before.trackId != placement.trackId)
          key: _seenAt(before, laneExtent, nestedLane),
    };
    for (final placement in layout.placementsById.values) {
      final element = placement.element;
      final moving = _elements[element.id] ??= _MovingElement(placement);
      // What is in something held goes along with it.
      final isHeld = placement.previewState != TimelinePreviewState.none;
      moving.placement = placement;
      if (leftFrom[element.id] case (final frame, final lane)) {
        final (frameNow, laneNow) = _seenAt(placement, laneExtent, nestedLane);
        moving.start.value += frame - frameNow;
        moving.end.value += frame - frameNow;
        moving.lane.value += lane - laneNow;
      }
      moving.start.pace = isHeld ? _held : _calm;
      moving.end.pace = moving.start.pace;
      head(moving.start, element.startFrame.toDouble());
      head(moving.end, element.endFrame.toDouble());
      head(moving.lane, placement.lane.toDouble());
      head(moving.height, placement.height.toDouble());
      head(moving.shown, 1);
    }
    for (final MapEntry(:key, value: element) in _elements.entries) {
      if (!layout.placementsById.containsKey(key)) head(element.shown, 0);
    }
    if (layout.tracks.isNotEmpty) _started = true;
    _forgetGone();
  }

  /// The frame and the lane, from the very top, where [placement] is seen now.
  (double, double) _seenAt(
    TimelineTrackBlockPlacement placement,
    double laneExtent,
    double nestedLane,
  ) {
    final own = poseOf(placement);
    final (frame, lane) = switch (_elements[placement.element.parentId]) {
      final owner? => switch (_seenAt(
        owner.placement,
        laneExtent,
        nestedLane,
      )) {
        (final frame, final lane) => (frame, lane + nestedLane),
      },
      null => (0.0, (_tracks[placement.trackId]?.top.value ?? 0) / laneExtent),
    };
    return (frame + own.start, lane + own.lane);
  }

  /// Marks the frames that [placed] covers on the ruler, or none.
  ///
  /// The marks follow it when it moves, and never travel from one element to
  /// the next: they come in where they belong, at once when it is held.
  void point(TimelinePlacedElement? placed, {required bool animate}) {
    if (placed == null) {
      animate ? _spanShown.target = 0 : _spanShown.jump(0);
      return;
    }
    final id = placed.element.id;
    if (_spanOf != id) _spanShown.jump(0);
    final (first, last) = _span = placed.frames;
    final jumps = !animate || _spanShown.value == 0;
    for (final (glide, to) in [
      (_spanStart, first.toDouble()),
      (_spanEnd, last + 1.0),
    ]) {
      jumps ? glide.jump(to) : glide.target = to;
    }
    _spanOf = id;
    _spanShown.pace = placed.isPrimaryPreview ? _held : _presence;
    animate ? _spanShown.target = 1 : _spanShown.jump(1);
  }

  TimelineSpan? get span => switch (_span) {
    (final first, final last) when _spanShown.value > 0 => TimelineSpan(
      first: first,
      last: last,
      start: _spanStart.value,
      end: _spanEnd.value,
      shown: _spanShown.value.clamp(0, 1),
    ),
    _ => null,
  };

  void guide(Set<TimelineGuide> guides, {required bool animate}) {
    for (final guide in guides) {
      _guides[guide] ??= _Glide(0, pace: _held);
    }
    for (final MapEntry(:key, value: shown) in _guides.entries) {
      final to = guides.contains(key) ? 1.0 : 0.0;
      animate ? shown.target = to : shown.jump(to);
    }
    _forgetGone();
  }

  /// The lines to draw, with how strongly.
  Map<TimelineGuide, double> get guides => {
    for (final MapEntry(:key, value: shown) in _guides.entries)
      key: shown.value.clamp(0, 1),
  };

  TimelinePose poseOf(TimelineTrackBlockPlacement placement) =>
      switch (_elements[placement.element.id]) {
        final moving? => TimelinePose(
          start: moving.start.value,
          end: moving.end.value,
          lane: moving.lane.value,
          height: moving.height.value,
          shown: moving.shown.value.clamp(0, 1),
        ),
        null => TimelinePose.atRest(placement),
      };

  /// The tracks from top to bottom, with those that are on their way out.
  List<TimelineTrackPose> get tracks => [
    for (final track in _tracks.values)
      TimelineTrackPose(
        layout: track.layout,
        top: track.top.value,
        height: track.height.value,
        shown: track.shown.value.clamp(0, 1),
      ),
  ].sortedBy<num>((track) => track.top);

  /// What leaves [track] and is not in its layout any more.
  Iterable<TimelineTrackBlockPlacement> leaving(TimelineTrackLayout track) =>
      _leaving(track.track.id, null, track.placements);

  /// What leaves the segment [owner] and is not in it any more.
  Iterable<TimelineTrackBlockPlacement> leavingOwner(
    TimelineTrackBlockPlacement owner,
  ) => _leaving(owner.trackId, owner.element.id, owner.children);

  Iterable<TimelineTrackBlockPlacement> _leaving(
    TimelineIdentifier track,
    TimelineIdentifier? owner,
    List<TimelineTrackBlockPlacement> still,
  ) => [
    for (final moving in _elements.values)
      if (moving.shown.target == 0 &&
          moving.placement.trackId == track &&
          moving.placement.element.parentId == owner &&
          still.none((it) => it.element.id == moving.placement.element.id))
        moving.placement,
  ];

  void tick(Duration elapsed) {
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    for (final glide in _glides) {
      glide.tick(seconds);
    }
    _forgetGone();
  }

  /// Puts everything where it is going.
  void finish() {
    for (final glide in _glides) {
      glide.jump(glide.target);
    }
    _forgetGone();
  }

  void _forgetGone() {
    bool gone(_Glide shown) => shown.value == 0 && shown.target == 0;
    _elements.removeWhere((_, element) => gone(element.shown));
    _tracks.removeWhere((_, track) => gone(track.shown) && gone(track.height));
    _guides.removeWhere((_, shown) => gone(shown));
  }
}
