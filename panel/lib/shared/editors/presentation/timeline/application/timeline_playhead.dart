import "package:typewriter_panel/typewriter_panel.dart";

part "timeline_playhead.freezed.dart";

/// Where something is that plays along a timeline now.
@freezed
abstract class TimelinePlayhead with _$TimelinePlayhead {
  const factory TimelinePlayhead({
    /// Whom it plays for.
    required String player,

    /// The frame it was at, at [since].
    required int frame,
    required DateTime since,

    /// Whether it goes on by itself, or waits.
    @Default(true) bool plays,
  }) = _TimelinePlayhead;

  const TimelinePlayhead._();

  static const framesPerSecond = 20;

  double at(DateTime now) =>
      frame +
      (plays
          ? max(0, now.difference(since).inMicroseconds) *
                framesPerSecond /
                Duration.microsecondsPerSecond
          : 0);
}
