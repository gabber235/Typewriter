import "package:typewriter_panel/typewriter_panel.dart";

/// Makes the tracks of a timeline taller or lower.
///
/// All of them keep the differences a person made between them. How high they
/// are belongs to the view, so it changes nothing on the page.
class TimelineSizing {
  const TimelineSizing({
    required this.controller,
    required this.layout,
    required this.lanes,
    required this.viewport,
    required this.moves,
  });

  final TimelineController controller;
  final TimelineLayoutResult layout;
  final TimelineLanes lanes;
  final TimelineViewport viewport;

  /// Whether a change glides instead of being there at once.
  final bool moves;

  /// How much one press makes them taller.
  static const step = 1.25;

  TimelineSizeOf measuresAt(TimelineHeights heights) =>
      (track) => lanes.at(heights.of(track));

  /// The measures now, and once the tracks stopped growing.
  TimelineSizeOf get now => measuresAt(controller.heights);
  TimelineSizeOf get wanted => measuresAt(controller.wantedHeights);

  TimelineStack _stackAt(TimelineHeights heights) =>
      TimelineStack(layout, measuresAt(heights));

  double _bounded(double scale) =>
      clampDouble(scale, lanes.lowestScale, lanes.highestScale);

  bool get canGrow => controller.wantedHeights.all < lanes.highestScale;
  bool get canShrink => controller.wantedHeights.all > lanes.lowestScale;

  /// Makes all tracks [by] times as high. What is [at] this height of the view
  /// stays there, or else the track [around], or what is in the middle.
  void all(
    double by, {
    double? at,
    TimelineIdentifier? around,
    bool glides = true,
  }) {
    final heights = controller.wantedHeights;
    _sizeAll(
      heights.withAll(_bounded(heights.all * by)),
      at: at ?? _middleOf(around),
      glides: glides,
    );
  }

  /// Gives all tracks their normal height, also those with one of their own.
  void normalAll({TimelineIdentifier? around}) =>
      _sizeAll(const TimelineHeights(), at: _middleOf(around));

  void _sizeAll(
    TimelineHeights heights, {
    required double at,
    bool glides = true,
  }) {
    final place = _stackAt(controller.heights)
        .placeAt(controller.verticalOffset + at);
    controller.size(
      heights,
      offsetAt: (heights) => _stackAt(heights).yOf(place) - at,
      animate: moves && glides,
    );
  }

  /// The height of the view at which the middle of [track] is, or its own
  /// middle where that does not show.
  double _middleOf(TimelineIdentifier? track) {
    final stack = _stackAt(controller.heights);
    if (track != null) {
      if (stack.topOf(track) case final top?) {
        final middle =
            top + stack.heightOf(track)! / 2 - controller.verticalOffset;
        if (middle > 0 && middle < viewport.planeHeight) return middle;
      }
    }
    return viewport.planeHeight / 2;
  }

  /// Makes only [track] [by] times as high and keeps it in view.
  void one(TimelineIdentifier track, double by) {
    final heights = controller.wantedHeights;
    _sizeOne(track, _bounded(heights.of(track)) * by);
  }

  /// Gives [track] the height of the others again.
  void normal(TimelineIdentifier track) =>
      _sizeOne(track, controller.wantedHeights.all);

  void _sizeOne(TimelineIdentifier track, double scale) {
    final heights = controller.wantedHeights;
    final to = heights.withOwn(track, _bounded(scale) / heights.all);
    controller.size(to, animate: moves);
    final stack = _stackAt(to);
    if (stack.topOf(track) case final top?) {
      controller.revealRow(viewport, top, top + stack.heightOf(track)!);
    }
  }

  /// Makes [track] [height] pixels high, at once for a hand that holds it.
  void drag(TimelineTrackLayout track, double height) {
    final heights = controller.wantedHeights;
    controller.size(
      heights.withOwn(
        track.track.id,
        lanes.scaleFor(track, height) / heights.all,
      ),
      animate: false,
    );
  }

  /// Lets [track] grow to [height] pixels.
  void toHeight(TimelineTrackLayout track, double height) =>
      _sizeOne(track.track.id, lanes.scaleFor(track, height));

  double heightOf(TimelineTrackLayout track) =>
      _heightAt(track, controller.wantedHeights.of(track.track.id));

  double normalHeightOf(TimelineTrackLayout track) =>
      _heightAt(track, controller.wantedHeights.all);

  double lowestOf(TimelineTrackLayout track) =>
      _heightAt(track, lanes.lowestScale);

  double highestOf(TimelineTrackLayout track) =>
      _heightAt(track, lanes.highestScale);

  double _heightAt(TimelineTrackLayout track, double scale) =>
      TimelineRows.of(track, lanes.at(scale)).height;
}
