import "package:typewriter_panel/typewriter_panel.dart";

/// The edit operation represented by an active timeline preview.
enum TimelineInteractionMode { move, resizeStart, resizeEnd }

/// Inclusive frame bounds used to constrain a preview.
///
/// Infinite bounds still clamp frames to zero, because timeline coordinates
/// cannot be negative.
class FrameRange {
  const FrameRange(this.startFrame, this.endFrame);

  final FrameConstraint startFrame;
  final FrameConstraint endFrame;
  bool isWithin(int frame) {
    return startFrame <= frame && endFrame >= frame;
  }

  int coerceIn(int frame) {
    return endFrame.coerceAtMost(startFrame.coerceAtLeast(frame));
  }
}

/// One side of a frame range, either fixed or bounded only by zero.
sealed class FrameConstraint {
  const FrameConstraint();

  const factory FrameConstraint.exact(int frame) = ExactFrameConstraint;
  const factory FrameConstraint.infinite() = InfiniteFrameConstraint;

  bool operator <=(int frame);
  bool operator >=(int frame);

  int coerceAtLeast(int frame);
  int coerceAtMost(int frame);
}

/// A frame bound fixed to one exact coordinate.
class ExactFrameConstraint implements FrameConstraint {
  const ExactFrameConstraint(this.frame);

  final int frame;

  @override
  bool operator <=(int frame) => this.frame <= frame;

  @override
  bool operator >=(int frame) => this.frame >= frame;

  @override
  int coerceAtLeast(int frame) => max(this.frame, frame);
  @override
  int coerceAtMost(int frame) => min(this.frame, frame);

  @override
  String toString() => "ExactFrameConstraint($frame)";
}

/// A frame bound with no upper limit and a zero lower limit.
class InfiniteFrameConstraint implements FrameConstraint {
  const InfiniteFrameConstraint();

  @override
  bool operator <=(int frame) => 0 <= frame;

  @override
  bool operator >=(int frame) => true;

  @override
  int coerceAtLeast(int frame) => max(0, frame);
  @override
  int coerceAtMost(int frame) => frame;

  @override
  String toString() => "InfiniteFrameConstraint";
}

/// Immutable draft of one element's frame change during an edit session.
///
/// [originalStartFrame] and [originalEndFrame] remain stable across updates so
/// pointer movement is interpreted from the gesture origin. The controller
/// owns these drafts temporarily. Committing or cancelling clears that state.
sealed class TimelinePreview {
  const TimelinePreview();

  TimelineIdentifier get id;
  int get originalStartFrame;
  int get originalEndFrame;
  int get startFrame;
  int get endFrame;

  /// The frames it moved, on whichever side.
  int get change => startFrame == originalStartFrame
      ? endFrame - originalEndFrame
      : startFrame - originalStartFrame;

  /// The owner it goes to, or null when it stays with its own.
  TimelineIdentifier? get into => null;

  TimelinePreview update(int frameDelta);
}

/// Draft move that preserves duration within an optional parent boundary.
class MoveTimelinePreview extends TimelinePreview {
  MoveTimelinePreview({
    required this.id,
    required this.startFrame,
    required this.endFrame,
    required this.frameRange,
    this.into,
    int? originalStartFrame,
    int? originalEndFrame,
  }) : originalStartFrame = originalStartFrame ?? startFrame,
       originalEndFrame = originalEndFrame ?? endFrame,
       assert(frameRange.isWithin(startFrame)),
       assert(frameRange.isWithin(endFrame));

  @override
  final TimelineIdentifier id;
  @override
  final int startFrame;
  @override
  final int endFrame;

  @override
  final int originalStartFrame;
  @override
  final int originalEndFrame;

  final FrameRange frameRange;

  @override
  final TimelineIdentifier? into;

  @override
  TimelinePreview update(int frameDelta) {
    final duration = originalEndFrame - originalStartFrame;
    var nextStart = frameRange.coerceIn(originalStartFrame + frameDelta);

    if (!frameRange.isWithin(nextStart + duration)) {
      final nextEnd = frameRange.coerceIn(nextStart + duration);
      if (frameRange.isWithin(nextEnd - duration)) {
        nextStart = nextEnd - duration;
      } else {
        return this;
      }
    }

    return MoveTimelinePreview(
      id: id,
      startFrame: nextStart,
      endFrame: nextStart + duration,
      originalStartFrame: originalStartFrame,
      originalEndFrame: originalEndFrame,
      frameRange: frameRange,
      into: into,
    );
  }
}

/// Draft change to a segment start, retaining its current end frame.
class ResizeStartTimelinePreview extends TimelinePreview {
  ResizeStartTimelinePreview({
    required this.id,
    required this.startFrame,
    required this.endFrame,
    required this.startFrameRange,
    int? originalStartFrame,
  }) : originalStartFrame = originalStartFrame ?? startFrame,
       originalEndFrame = endFrame,
       assert(startFrameRange.isWithin(startFrame));

  @override
  final TimelineIdentifier id;
  @override
  final int startFrame;
  @override
  final int endFrame;

  @override
  final int originalStartFrame;
  @override
  final int originalEndFrame;

  final FrameRange startFrameRange;

  @override
  TimelinePreview update(int frameDelta) {
    final nextStart = startFrameRange.coerceIn(originalStartFrame + frameDelta);
    return ResizeStartTimelinePreview(
      id: id,
      startFrame: nextStart,
      endFrame: endFrame,
      originalStartFrame: originalStartFrame,
      startFrameRange: startFrameRange,
    );
  }
}

/// Draft change to a segment end, never allowing it before its start.
class ResizeEndTimelinePreview extends TimelinePreview {
  ResizeEndTimelinePreview({
    required this.id,
    required this.startFrame,
    required this.endFrame,
    required this.endFrameRange,
    int? originalEndFrame,
  }) : originalStartFrame = startFrame,
       originalEndFrame = originalEndFrame ?? endFrame,
       assert(endFrameRange.isWithin(endFrame));

  @override
  final TimelineIdentifier id;
  @override
  final int startFrame;
  @override
  final int endFrame;

  @override
  final int originalStartFrame;
  @override
  final int originalEndFrame;

  final FrameRange endFrameRange;

  @override
  TimelinePreview update(int frameDelta) {
    final nextEnd = max(
      startFrame,
      endFrameRange.coerceIn(originalEndFrame + frameDelta),
    );
    return ResizeEndTimelinePreview(
      id: id,
      startFrame: startFrame,
      endFrame: nextEnd,
      originalEndFrame: originalEndFrame,
      endFrameRange: endFrameRange,
    );
  }
}

/// Owns the timeline's transient viewport animation and edit previews.
///
/// [Timeline] is the lifecycle owner and disposes this controller through the
/// hook. The controller does not mutate [TimelineData] or persist changes. It
/// clamps pan offsets to nonnegative coordinates, applies caller supplied zoom
/// bounds in [zoomAt], and converts pixel movement to frame deltas.
class TimelineController extends ChangeNotifier {
  TimelineController({
    required TickerProvider tickerProvider,
    this._headerWidth = 200,
    double pixelsPerFrame = 6,
  }) : _pixelsPerFrame = SpringValue(value: pixelsPerFrame) {
    _ticker = tickerProvider.createTicker(_tick);
  }

  /// What a person already works with, by a click, the keyboard or a search. It
  /// is simply there while the rest of the page still arrives.
  Set<TimelineIdentifier> inUse = const {};

  double _headerWidth;
  final SpringValue _horizontalOffset = SpringValue(value: 0);
  final SpringValue _verticalOffset = SpringValue(value: 0);
  final SpringValue _pixelsPerFrame;

  List<SpringValue> get _animations => [
    _horizontalOffset,
    _verticalOffset,
    _pixelsPerFrame,
    ..._heightSprings,
  ];

  final SpringValue _allHeights = SpringValue(value: 1);
  final _ownHeights = <TimelineIdentifier, SpringValue>{};
  Iterable<SpringValue> get _heightSprings => [
    _allHeights,
    ..._ownHeights.values,
  ];

  /// What keeps its place in the view while the heights change.
  double Function(TimelineHeights heights)? _offsetAt;

  /// Everything on its way to its place. It moves with this controller.
  final TimelineMotion motion = TimelineMotion();

  var _previews = const <TimelinePreview>[];

  /// What a person let go, until the caller has it in its data.
  var _landing = const <TimelinePreview>[];

  /// The segment that goes along while a person asks for it.
  TimelinePreview? _neighbour;
  var _together = false;
  TimelineSnapping? _snapping;
  var _guides = const <TimelineGuide>{};
  double? _maxHorizontalOffset;
  double? _maxVerticalOffset;

  late final Ticker _ticker;
  Duration _lastElapsedDuration = Duration.zero;

  double get headerWidth => _headerWidth;
  double get horizontalOffset => _horizontalOffset.value;
  double get verticalOffset => _verticalOffset.value;
  double get pixelsPerFrame => _pixelsPerFrame.value;

  /// How high the tracks are now.
  TimelineHeights get heights => TimelineHeights(
    all: _allHeights.value,
    own: {
      for (final MapEntry(:key, value: own) in _ownHeights.entries)
        key: own.value,
    },
  );

  /// How high the tracks are once they stopped growing.
  TimelineHeights get wantedHeights => TimelineHeights(
    all: _allHeights.target,
    own: {
      for (final MapEntry(:key, value: own) in _ownHeights.entries)
        if (own.target != 1) key: own.target,
    },
  );
  bool get inPreview => _previews.isNotEmpty;

  List<TimelinePreview> get previews => _previews;

  /// What the layout shows instead of the data.
  List<TimelinePreview> get shownPreviews => inPreview ? _previews : _landing;

  /// Where what a person holds rests on something.
  Set<TimelineGuide> get guides => _guides;

  /// The edge under the pointer, which both segments it touches can show.
  final pointedEdge = ValueNotifier<TimelinePointedEdge?>(null);

  /// How far a person can scroll. What is there already may be further.
  void setExtent({required double horizontal, required double vertical}) {
    _maxHorizontalOffset = max(0, horizontal);
    _maxVerticalOffset = max(0, vertical);
  }

  /// Runs until everything is in its place, also when it is built now.
  void keepMoving() {
    if (motion.moves) _startTicker();
  }

  void _startTicker() {
    if (_ticker.isActive) return;
    _lastElapsedDuration = Duration.zero;
    _ticker.start();
  }

  void setHeaderWidth(double width) {
    if (_headerWidth == width) return;
    _headerWidth = width;
    notifyListeners();
  }

  /// Makes the tracks as high as [wanted]. With [offsetAt] the timeline scrolls
  /// along, such as to keep what is under the pointer there.
  void size(
    TimelineHeights wanted, {
    double Function(TimelineHeights heights)? offsetAt,
    bool animate = true,
  }) {
    for (final track in {..._ownHeights.keys, ...wanted.own.keys}) {
      final own = _ownHeights[track] ??= SpringValue(value: 1);
      final to = wanted.own[track] ?? 1;
      own.target = to;
      if (!animate) own.value = to;
    }
    _allHeights.target = wanted.all;
    if (!animate) {
      _allHeights.value = wanted.all;
      _ownHeights.removeWhere((_, own) => own.target == 1);
      _offsetAt = null;
      if (offsetAt != null) _verticalOffset.value = max(0, offsetAt(wanted));
      return notifyListeners();
    }
    _offsetAt = offsetAt;
    _startTicker();
  }

  void panBy({double dx = 0, double dy = 0, bool animate = true}) {
    if (dx == 0 && dy == 0) return;
    _offsetAt = null;
    final nextHorizontalOffset = _within(
      _horizontalOffset.target,
      dx,
      _maxHorizontalOffset,
    );
    final nextVerticalOffset = _within(
      _verticalOffset.target,
      dy,
      _maxVerticalOffset,
    );
    if (nextHorizontalOffset == _horizontalOffset.target &&
        nextVerticalOffset == _verticalOffset.target) {
      return;
    }
    if (animate) {
      _horizontalOffset.target = nextHorizontalOffset;
      _verticalOffset.target = nextVerticalOffset;
      _startTicker();
    } else {
      _horizontalOffset.value = nextHorizontalOffset;
      _verticalOffset.value = nextVerticalOffset;
      notifyListeners();
    }
  }

  double _within(double offset, double by, double? most) =>
      (offset + by).clamp(0.0, max(offset, most ?? double.infinity));

  void zoomAt({
    required double localDx,
    required double scaleDelta,
    required double minPixelsPerFrame,
    required double maxPixelsPerFrame,
    bool animate = true,
  }) {
    final oldPixelsPerFrame = _pixelsPerFrame.target;
    final nextPixelsPerFrame = (oldPixelsPerFrame * scaleDelta).clamp(
      minPixelsPerFrame,
      maxPixelsPerFrame,
    );
    if (oldPixelsPerFrame == nextPixelsPerFrame) return;
    final anchorFrame =
        (_horizontalOffset.target + localDx) / oldPixelsPerFrame;
    final nextHorizontalOffset = max(
      0.0,
      anchorFrame * nextPixelsPerFrame - localDx,
    );
    if (animate) {
      _pixelsPerFrame.target = nextPixelsPerFrame;
      _horizontalOffset.target = nextHorizontalOffset;
      _startTicker();
    } else {
      _pixelsPerFrame.value = nextPixelsPerFrame;
      _horizontalOffset.value = nextHorizontalOffset;
      notifyListeners();
    }
  }

  /// Shows what [look] shows, at once.
  void show(TimelineLook look) {
    _horizontalOffset.value = look.horizontalOffset;
    _verticalOffset.value = look.verticalOffset;
    _pixelsPerFrame.value = look.pixelsPerFrame;
    size(look.heights, animate: false);
  }

  /// Fits nonempty timeline content into ready viewport geometry.
  ///
  /// Returns whether the fit was applied. A false result means content or
  /// geometry is not ready yet and the existing viewport state is preserved.
  bool resetZoom(
    TimelineViewport viewport,
    TimelineLayoutResult layout, {
    required double minPixelsPerFrame,
    required double maxPixelsPerFrame,
    bool animate = true,
  }) {
    if (!viewport.planeWidth.isFinite ||
        viewport.planeWidth <= 0 ||
        layout.placementsById.isEmpty) {
      return false;
    }

    // What is in a segment never reaches beyond it.
    final elements = [
      for (final track in layout.tracks)
        for (final placement in track.placements) placement.element,
    ];
    final startFrame = elements.map((it) => it.startFrame).min;
    final endFrame = elements.map((it) => it.endFrame).max;

    final displayFrameSpan = max(1, endFrame - startFrame);

    final width = viewport.planeWidth;
    final nextPixelsPerFrame = (width / displayFrameSpan).clamp(
      minPixelsPerFrame,
      maxPixelsPerFrame,
    );
    final nextHorizontalOffset = max(0.0, startFrame * nextPixelsPerFrame);
    if (nextPixelsPerFrame == _pixelsPerFrame.target &&
        nextHorizontalOffset == _horizontalOffset.target) {
      return true;
    }
    if (animate) {
      _pixelsPerFrame.target = nextPixelsPerFrame;
      _horizontalOffset.target = nextHorizontalOffset;
      _startTicker();
    } else {
      _pixelsPerFrame.value = nextPixelsPerFrame;
      _horizontalOffset.value = nextHorizontalOffset;
      notifyListeners();
    }
    return true;
  }

  /// Scrolls no further than it takes to show the row from [top] to [bottom], or
  /// its start when it is higher than the view.
  void revealRow(TimelineViewport viewport, double top, double bottom) {
    final now = _verticalOffset.target;
    final to = min(top, max(now, bottom - viewport.planeHeight));
    if (to == now) return;
    _verticalOffset.target = to;
    _startTicker();
  }

  /// Brings [place] on the whole timeline to the middle, unless some of it
  /// shows already. Of what is larger than the view the start shows.
  void bringToMiddle(
    TimelineViewport viewport,
    Rect place, {
    bool animate = true,
  }) {
    final view = Rect.fromLTWH(
      _horizontalOffset.target,
      _verticalOffset.target,
      viewport.planeWidth,
      viewport.planeHeight,
    );
    if (view.overlaps(place)) return;
    double middle(double from, double to, double size, double? furthest) =>
        clampDouble(
          min(from, (from + to - size) / 2),
          0,
          furthest ?? double.infinity,
        );
    final horizontal = middle(
      place.left,
      place.right,
      view.width,
      _maxHorizontalOffset,
    );
    final vertical = middle(
      place.top,
      place.bottom,
      view.height,
      _maxVerticalOffset,
    );
    if (animate) {
      _horizontalOffset.target = horizontal;
      _verticalOffset.target = vertical;
      return _startTicker();
    }
    _horizontalOffset.value = horizontal;
    _verticalOffset.value = vertical;
    notifyListeners();
  }

  /// Scrolls no further than it takes to show [element] with some room.
  void reveal(TimelineViewport viewport, TimelinePlacedElement element) {
    double shownFrom(double offset, double size, double from, double to) {
      final room = min(48.0, size / 4);
      if (from - room < offset || to - from + 2 * room > size) {
        return max(0, from - room);
      }
      return max(offset, to + room - size);
    }

    // Where it is going, since it may still be on its way.
    final (first, last) = element.frames;
    final rect = element.element is TimelineKeyframe
        ? element.rect
        : Rect.fromLTRB(
            viewport.frameToPixel(first),
            element.rect.top,
            viewport.frameToPixel(last + 1),
            element.rect.bottom,
          );
    final horizontal = shownFrom(
      _horizontalOffset.target,
      viewport.planeWidth,
      rect.left,
      rect.right,
    );
    final vertical = shownFrom(
      _verticalOffset.target,
      viewport.planeHeight,
      rect.top,
      rect.bottom,
    );
    if (horizontal == _horizontalOffset.target &&
        vertical == _verticalOffset.target) {
      return;
    }
    _horizontalOffset.target = horizontal;
    _verticalOffset.target = vertical;
    _startTicker();
  }

  /// Starts to edit [previews], and drops an edit that was not finished.
  ///
  /// A [neighbour] goes along for as long as [updateInteraction] is told to
  /// move both. [snapping] pulls to what is around.
  void startInteractionSession({
    required List<TimelinePreview> previews,
    TimelinePreview? neighbour,
    TimelineSnapping? snapping,
  }) {
    _previews = List.unmodifiable(previews);
    _landing = const [];
    _neighbour = neighbour;
    _together = false;
    _snapping = snapping;
    _guides = const {};
    notifyListeners();
  }

  /// Goes on with [move], which takes what is held to another owner.
  void moveInto(MoveTimelinePreview move) {
    final held = _previews.firstWhereOrNull((it) => it.id == move.id);
    if (held == null || held.into == move.into) return;
    _previews = List.unmodifiable([
      for (final preview in _previews)
        if (preview == held) move else preview,
    ]);
    notifyListeners();
  }

  /// Moves the edit to [deltaPixels] from where it started.
  ///
  /// [together] takes the neighbour along, and letting go of it puts that back.
  /// With a [rulerStep] the edit is pulled to what is near, and without one it
  /// goes free.
  void updateInteraction(
    double deltaPixels, {
    bool together = false,
    int? rulerStep,
  }) {
    final wanted = deltaPixels / _pixelsPerFrame.target;
    final snapping = rulerStep == null ? null : _snapping;
    _edit(
      together: together,
      deltaOf: (own) =>
          snapping?.deltaFor(
            own,
            wanted,
            pixelsPerFrame: _pixelsPerFrame.target,
            rulerStep: rulerStep!,
          ) ??
          wanted.round(),
      guidesOf: () => snapping?.guidesFor(_previews, rulerStep: rulerStep!),
    );
  }

  /// Moves the edit to [frames] from where it started, at every zoom, and
  /// [together] with the neighbour as [updateInteraction] does.
  void moveInteraction(int frames, {bool together = false}) =>
      _edit(together: together, deltaOf: (_) => frames);

  void _edit({
    required bool together,
    required int Function(List<TimelinePreview> own) deltaOf,
    Set<TimelineGuide>? Function()? guidesOf,
  }) {
    if (_previews.isEmpty) return;
    final own = [
      for (final preview in _previews)
        if (!_together || preview.id != _neighbour?.id) preview,
    ];
    _together = together && _neighbour != null;
    _previews = List.unmodifiable(
      _alike([...own, if (_together) _neighbour!], deltaOf(own)),
    );
    _guides = guidesOf?.call() ?? const {};
    notifyListeners();
  }

  /// Moves all of [previews] by [delta], or by as much as every one can, so
  /// two that touch keep touching.
  List<TimelinePreview> _alike(List<TimelinePreview> previews, int delta) {
    final moved = [for (final preview in previews) preview.update(delta)];
    final possible = moved
        .map((it) => it.change)
        .minByOrNull((it) => it.abs())!;
    return possible == delta
        ? moved
        : [for (final preview in previews) preview.update(possible)];
  }

  /// Ends the edit and returns it for the caller to save.
  ///
  /// The timeline goes on showing it until [landed], so nothing jumps back
  /// while the caller takes it over.
  List<TimelinePreview> finishInteractionSession() {
    final finished = _previews;
    if (finished.isEmpty) return const [];
    _landing = finished;
    _endSession();
    return finished;
  }

  /// The data has what was let go, or never will.
  void landed() {
    if (_landing.isEmpty) return;
    _landing = const [];
    notifyListeners();
  }

  /// Drops the edit. Everything glides back to where the data has it.
  void cancelInteraction() {
    if (_previews.isEmpty) return;
    _endSession();
  }

  void _endSession() {
    _previews = const [];
    _neighbour = null;
    _together = false;
    _snapping = null;
    _guides = const {};
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    final delta = elapsed - _lastElapsedDuration;
    _lastElapsedDuration = elapsed;
    final animations = _animations;
    if (animations.none((a) => a.isAnimating) && !motion.moves) {
      _ticker.stop();
      return;
    }

    for (final animation in animations) {
      animation.tick(delta);
    }
    motion.tick(delta);
    if (_offsetAt case final offsetAt?) {
      _verticalOffset.value = max(0, offsetAt(heights));
      if (_heightSprings.none((it) => it.isAnimating)) _offsetAt = null;
    }

    notifyListeners();
  }

  @override
  void dispose() {
    // A drag that ends after this has nothing left to drop.
    _previews = const [];
    _ticker.dispose();
    pointedEdge.dispose();
    super.dispose();
  }
}

/// How a person left a timeline: where it was scrolled and zoomed, and how high
/// its tracks were. It lives in the [PageStorage] around it, beside the scroll offsets Flutter keeps there.
@immutable
class TimelineLook {
  TimelineLook.of(TimelineController controller, {this.selected = const {}})
    : horizontalOffset = controller._horizontalOffset.target,
      verticalOffset = controller._verticalOffset.target,
      pixelsPerFrame = controller._pixelsPerFrame.target,
      heights = controller.wantedHeights;

  static const _key = "timeline look";

  static TimelineLook? leftAt(BuildContext context) =>
      PageStorage.maybeOf(context)?.readState(context, identifier: _key)
          as TimelineLook?;

  final double horizontalOffset;
  final double verticalOffset;
  final double pixelsPerFrame;
  final TimelineHeights heights;

  /// What was selected, which stays out of sight when it was.
  final Set<TimelineIdentifier> selected;

  void leave(BuildContext context) =>
      PageStorage.maybeOf(context)?.writeState(context, this, identifier: _key);
}

/// Creates and disposes a controller with the widget's ticker lifecycle.
TimelineController useTimelineController({
  required TickerProvider tickerProvider,
  double headerWidth = 200,
}) {
  return use(_TimelineControllerHook(headerWidth, tickerProvider));
}

class _TimelineControllerHook extends Hook<TimelineController> {
  const _TimelineControllerHook(this.headerWidth, this.tickerProvider);

  final double headerWidth;
  final TickerProvider tickerProvider;

  @override
  _TimelineControllerHookState createState() => _TimelineControllerHookState();
}

class _TimelineControllerHookState
    extends HookState<TimelineController, _TimelineControllerHook> {
  late TimelineController controller;

  @override
  void initHook() {
    super.initHook();
    controller = TimelineController(
      headerWidth: hook.headerWidth,
      tickerProvider: hook.tickerProvider,
    );
    controller.addListener(_onUpdate);
  }

  void _onUpdate() {
    setState(() {});
  }

  @override
  void didUpdateHook(_TimelineControllerHook oldHook) {
    super.didUpdateHook(oldHook);
    if (hook.headerWidth != oldHook.headerWidth) {
      controller.setHeaderWidth(hook.headerWidth);
    }
  }

  @override
  TimelineController build(BuildContext context) => controller;

  @override
  void dispose() {
    controller
      ..removeListener(_onUpdate)
      ..dispose();
  }

  @override
  String debugLabel = "TimelineController";

  @override
  bool get debugSkipValue => true;
}
