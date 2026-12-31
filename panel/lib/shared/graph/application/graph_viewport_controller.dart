import "package:typewriter_panel/typewriter_panel.dart";

/// Owns the graph viewport transform and its cancellable animations.
///
/// The controller owns both animation and transformation resources. Call
/// [dispose] when the graph leaves the tree. Scale limits are enforced by
/// [zoomAt]; direct transform changes remain the responsibility of the viewer.
class GraphViewportController {
  GraphViewportController({
    required TickerProvider tickerProvider,
    required Matrix4 initialTransform,
  }) : transformation = TransformationController(initialTransform),
       _animation = AnimationController(
         vsync: tickerProvider,
         duration: const Duration(milliseconds: 250),
       );

  final TransformationController transformation;
  final AnimationController _animation;
  VoidCallback? _valueListener;
  AnimationStatusListener? _statusListener;

  /// The way of the running animation.
  Matrix4Tween? _way;

  /// Where the running animation ends.
  Matrix4? get _goal => _way?.end;

  /// Whether everything goes to its place at once, for reduced motion.
  bool still = false;

  /// Whether it is on its way to another place.
  bool get moving => _way != null;

  /// What stays in view when the room for the scene changes, such as the element
  /// that is selected. Every way to go somewhere else lets it go for good.
  Rect? kept;

  /// Stops where it is, for a person who takes over.
  void hold() {
    kept = null;
    _stop();
  }

  void _stop() {
    _animation.stop();
    _removeAnimationListeners();
  }

  /// Animates the viewport to [target], replacing any active animation.
  void animateTo(
    Matrix4 target, {
    Duration duration = const Duration(milliseconds: 250),
    Curve curve = Curves.easeOutCubic,
  }) {
    _stop();
    if (still) {
      transformation.value = target;
      return;
    }
    final way = _way = Matrix4Tween(
      begin: Matrix4.copy(transformation.value),
      end: target,
    );
    final tween = way.animate(
      CurvedAnimation(parent: _animation, curve: curve),
    );

    void valueListener() {
      transformation.value = tween.value;
    }

    void statusListener(AnimationStatus status) {
      if (status != AnimationStatus.completed &&
          status != AnimationStatus.dismissed) {
        return;
      }
      transformation.value = way.end!;
      _removeAnimationListeners();
    }

    _valueListener = valueListener;
    _statusListener = statusListener;
    _animation
      ..duration = duration
      ..reset()
      ..addListener(valueListener)
      ..addStatusListener(statusListener)
      ..forward();
  }

  double get scale => transformation.value.getMaxScaleOnAxis();

  /// Moves the scene along with a hand that holds its ground.
  void pan(Offset by) {
    hold();
    transformation.value = Matrix4.translationValues(by.dx, by.dy, 0)
      ..multiply(transformation.value);
  }

  /// Rolls on for a moment after a hand let go at [velocity], in pixels per
  /// second.
  void roll(Offset velocity) {
    if (still || velocity.distance < kMinFlingVelocity) return;
    final by = velocity / 11;
    animateTo(
      Matrix4.translationValues(by.dx, by.dy, 0)
        ..multiply(transformation.value),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutQuart,
    );
  }

  /// Zooms around a viewport point while respecting the scale limits.
  ///
  /// Steps that follow each other, such as those of a wheel, add up: each goes
  /// on from where the last one ends.
  void zoomAt(
    Offset focalPoint,
    double scaleFactor, {
    Duration duration = const Duration(milliseconds: 250),
  }) {
    kept = null;
    final from = _goal ?? transformation.value;
    final scenePoint = MatrixUtils.transformPoint(
      Matrix4.inverted(from),
      focalPoint,
    );
    final currentScale = from.getMaxScaleOnAxis();
    final targetScale = (currentScale * scaleFactor).clamp(
      Graph.kGraphMinScale,
      Graph.kGraphMaxScale,
    );
    final appliedScale = targetScale / currentScale;
    final target = Matrix4.copy(from)
      ..translateByDouble(scenePoint.dx, scenePoint.dy, 0, 1)
      // The scale is read from the longest axis, so every axis takes it.
      ..scaleByDouble(appliedScale, appliedScale, appliedScale, 1)
      ..translateByDouble(-scenePoint.dx, -scenePoint.dy, 0, 1);
    animateTo(target, duration: duration);
  }

  /// Keeps the scene point at the viewport's center there after the viewport
  /// grew by [sizeChange], such as when a pane opens beside the graph. What is
  /// on its way to the middle still arrives there.
  void keepCenter({required Offset sizeChange}) {
    Matrix4 moved(Matrix4 from) =>
        Matrix4.translationValues(sizeChange.dx / 2, sizeChange.dy / 2, 0)
          ..multiply(from);
    if (_way case final way?) {
      way
        ..begin = moved(way.begin!)
        ..end = moved(way.end!);
    }
    transformation.value = moved(transformation.value);
  }

  /// Puts the scene where all of [content] shows in [viewport], never larger
  /// than life. [smallest] stops it from getting too small to read; what does
  /// not fit then begins at the start.
  static Matrix4 framing(
    Rect content,
    Size viewport, {
    double smallest = Graph.kGraphMinScale,
  }) {
    const side = 24.0;
    final room = Size(
      max(1, viewport.width - side * 2),
      max(1, viewport.height - side * 2),
    );
    final across = room.width / content.width;
    final down = room.height / content.height;
    final whole = min(across, down);
    final scale = clampDouble(whole >= smallest ? whole : across, smallest, 1);
    double start(double room, double length) => max(0, (room - length) / 2);
    return Matrix4.identity()
      ..translateByDouble(
        side + start(room.width, content.width * scale) - content.left * scale,
        side + start(room.height, content.height * scale) - content.top * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
  }

  /// Where a canvas with [elements] opens: with all of them on screen where
  /// they can still be worked with, and otherwise where the first of them
  /// stand together. An empty corner never shows first, and where there is room
  /// no element lies under what stands in the corner over the graph, [edge]
  /// away from its sides.
  static Matrix4 opening(
    Iterable<Rect> elements,
    Size viewport, {
    EdgeInsets edge = EdgeInsets.zero,
  }) {
    final placed = _firstLook(elements, viewport);
    final shown = [
      for (final one in elements) MatrixUtils.transformRect(placed, one),
    ].where((Offset.zero & viewport).overlaps).toList();
    if (shown.isEmpty) return placed;
    // The small map only shows while something is out of sight.
    final fits = shown.length == elements.length;
    final area = fits ? GraphCorner.bar : GraphCorner.map;
    final corner = GraphCorner.of(
      viewport,
      Size(area.width + edge.left, area.height + edge.bottom),
    );
    List<Rect> under(Offset by) => [
      for (final one in shown)
        if (one.shift(by).overlaps(corner)) one.shift(by),
    ];
    final covered = under(Offset.zero);
    if (covered.isEmpty) return placed;
    const near = 16.0;
    final all = shown.reduce((all, one) => all.expandToInclude(one));
    final up = corner.top - near - covered.map((it) => it.bottom).max;
    final right = corner.right + near - covered.map((it) => it.left).min;
    final ways = [
      if (all.top + up >= near) Offset(0, up),
      if (fits ? all.right + right <= viewport.width - near : right < 160)
        Offset(right, 0),
    ];
    final best = ways
        .sortedBy<num>((way) => way.distance)
        .firstWhereOrNull((way) => under(way).isEmpty);
    return best == null
        ? placed
        : (Matrix4.translationValues(best.dx, best.dy, 0)..multiply(placed));
  }

  static Matrix4 _firstLook(Iterable<Rect> elements, Size viewport) {
    const side = 40.0;
    const readable = 0.8;
    const above = 60.0;
    final all = elements.fold<Rect?>(
      null,
      (all, one) => all?.expandToInclude(one) ?? one,
    );
    if (all == null) return Matrix4.identity();
    final whole = min(
      max(1, viewport.width - side * 2) / all.width,
      max(1, viewport.height - side * 2) / all.height,
    );
    if (whole >= readable) {
      final scale = min(whole, 1.0);
      final at = viewport.center(Offset.zero) - all.center * scale;
      return Matrix4.identity()
        ..translateByDouble(at.dx, at.dy, 0, 1)
        ..scaleByDouble(scale, scale, scale, 1);
    }

    final room = Size(
      max(1, viewport.width - side * 2) / readable,
      max(1, viewport.height - side * 2) / readable,
    );
    var best = double.negativeInfinity;
    var place = all.topLeft;
    final corners = {
      all.topLeft,
      for (final one in elements) ...[
        one.topLeft,
        Offset(all.left, one.top),
        Offset(one.left, all.top),
      ],
    };
    for (final corner in corners) {
      final shown = corner & room;
      final held = elements.where(
        (it) =>
            it.left >= shown.left &&
            it.top >= shown.top &&
            it.right <= shown.right &&
            it.bottom <= shown.bottom,
      );
      // One screen further away costs as much as four elements less.
      final far =
          (corner.dx - all.left) / room.width +
          (corner.dy - all.top) / room.height;
      final most = held.length - far * 4;
      if (held.isEmpty || most <= best) continue;
      final group = held.reduce((all, one) => all.expandToInclude(one));
      final start = Offset(
        group.left,
        group.top - clampDouble((room.height - group.height) / 2, 0, above),
      );
      final window =
          (start - const Offset(side, side) / readable) & viewport / readable;
      // One that is cut where the canvas begins costs as much as two, and so
      // does one before it on a row that shows: a row begins with its first.
      final cut = elements.where(
        (it) =>
            it.top < window.bottom &&
            it.bottom > window.top &&
            it.left < window.right &&
            (it.left < window.left ||
                it.right > window.left && it.top < window.top),
      );
      final worth = most - cut.length * 2;
      if (worth <= best) continue;
      best = worth;
      place = start;
    }
    return Matrix4.identity()
      ..translateByDouble(
        side - place.dx * readable,
        side - place.dy * readable,
        0,
        1,
      )
      ..scaleByDouble(readable, readable, readable, 1);
  }

  /// Goes to where all of [content] shows in [viewport]. The way is long, so it
  /// leaves and arrives calmly.
  void showAll(Rect content, Size viewport) {
    kept = null;
    animateTo(
      framing(content, viewport),
      duration: const Duration(milliseconds: 460),
      curve: Curves.easeInOutCubic,
    );
  }

  /// The part of the scene that shows in [viewport].
  Rect visible(Size viewport) => MatrixUtils.transformRect(
    Matrix4.inverted(transformation.value),
    Offset.zero & viewport,
  );

  /// Brings [point] of the scene to the middle of [viewport], at this size.
  void lookAt(Offset point, Size viewport, {required bool animate}) {
    kept = null;
    final shown = MatrixUtils.transformPoint(transformation.value, point);
    final by = viewport.center(Offset.zero) - shown;
    final target = Matrix4.translationValues(by.dx, by.dy, 0)
      ..multiply(transformation.value);
    if (animate) return animateTo(target);
    hold();
    transformation.value = target;
  }

  /// Whether all of [content] shows in [viewport].
  bool shows(Rect content, Size viewport) {
    final shown = MatrixUtils.transformRect(transformation.value, content);
    return shown.left >= -1 &&
        shown.top >= -1 &&
        shown.right <= viewport.width + 1 &&
        shown.bottom <= viewport.height + 1;
  }

  /// Keeps [content] in view from now on, with what lies over the scene at
  /// [beside], in pixels of [viewport]. The scene only moves when part of
  /// [content] does not show.
  void keepInView(
    Rect content,
    Size viewport, {
    Iterable<Rect> beside = const [],
  }) {
    kept = content;
    final going = _goal ?? transformation.value;
    final shown = MatrixUtils.transformRect(going, content);
    final room = (Offset.zero & viewport).inflate(1);
    final whole =
        room.contains(shown.topLeft) && room.contains(shown.bottomRight);
    if (whole && !beside.any(shown.overlaps)) return;
    reveal(content, viewport, beside: beside);
  }

  /// Moves only as far as [content] needs to show in [viewport]. Of something
  /// larger the start shows, which is where its name is. It comes to stand next
  /// to what lies over the scene at [beside], in pixels of [viewport], when
  /// there is room for that.
  void reveal(
    Rect content,
    Size viewport, {
    bool animate = true,
    Iterable<Rect> beside = const [],
  }) {
    const margin = 24.0;
    const name = 120.0;
    final going = _goal ?? transformation.value;
    final shown = MatrixUtils.transformRect(going, content);
    double push(double start, double end, double room) {
      if (start < margin) return margin - start;
      final fits = end - start <= room - margin * 2;
      return min(0, room - margin - (fits ? end : start + name));
    }

    final inside = Offset(
      push(shown.left, shown.right, viewport.width),
      push(shown.top, shown.bottom, viewport.height),
    );
    final by = inside + _wayBeside(shown.shift(inside), viewport, beside);
    if (by.distanceSquared < 0.01) return;
    final target = Matrix4.translationValues(by.dx, by.dy, 0)..multiply(going);
    if (animate) return animateTo(target);
    _stop();
    transformation.value = target;
  }

  /// The shortest way for [shown] out from under what is at [beside], or none
  /// when it would leave [viewport] or end below something else.
  static Offset _wayBeside(Rect shown, Size viewport, Iterable<Rect> beside) {
    const air = 16.0;
    final taken = [for (final one in beside) one.inflate(air)];
    bool free(Rect place) => !taken.any(place.overlaps);
    if (free(shown)) return Offset.zero;
    final room = (Offset.zero & viewport).deflate(air);
    bool fits(Rect place) =>
        place.left >= room.left &&
        place.top >= room.top &&
        place.right <= room.right &&
        place.bottom <= room.bottom;
    final ways = [
      for (final one in taken) ...[
        Offset(0, one.top - shown.bottom),
        Offset(one.left - shown.right, 0),
        Offset(0, one.bottom - shown.top),
        Offset(one.right - shown.left, 0),
      ],
    ].sortedBy<num>((way) => way.distance);
    return ways.firstWhereOrNull((way) {
          final place = shown.shift(way);
          return fits(place) && free(place);
        }) ??
        Offset.zero;
  }

  void _removeAnimationListeners() {
    final valueListener = _valueListener;
    final statusListener = _statusListener;
    if (valueListener != null) _animation.removeListener(valueListener);
    if (statusListener != null) {
      _animation.removeStatusListener(statusListener);
    }
    _valueListener = null;
    _statusListener = null;
    _way = null;
  }

  void dispose() {
    _removeAnimationListeners();
    _animation.dispose();
    transformation.dispose();
  }
}

/// How a person left a graph: what stood in the middle, how large, and what
/// was selected. Another size of window shows the same.
///
/// It lives in the [PageStorage] around the graph, beside the scroll offsets
/// Flutter keeps there.
@immutable
class GraphCamera {
  const GraphCamera({
    required this.center,
    required this.scale,
    required this.selected,
  });

  static const _key = "graph camera";

  static GraphCamera? leftAt(BuildContext context) =>
      PageStorage.maybeOf(context)?.readState(context, identifier: _key)
          as GraphCamera?;

  static const _goal = "graph goal";

  /// Lets the graph that opens with [storage] begin in the middle of [elements].
  static void sendTo(
    PageStorageBucket storage,
    BuildContext context,
    Set<GraphIdentifier> elements,
  ) => storage.writeState(context, elements, identifier: _goal);

  /// The elements to begin with, once.
  static Set<GraphIdentifier> takeGoal(BuildContext context) {
    final storage = PageStorage.maybeOf(context);
    final goal = storage?.readState(context, identifier: _goal);
    if (goal is! Set<GraphIdentifier>) return const {};
    storage!.writeState(context, null, identifier: _goal);
    return goal;
  }

  final Offset center;
  final double scale;
  final Set<GraphIdentifier> selected;

  void leave(BuildContext context) =>
      PageStorage.maybeOf(context)?.writeState(context, this, identifier: _key);

  Matrix4 over(Size viewport) => Matrix4.identity()
    ..translateByDouble(
      viewport.width / 2 - center.dx * scale,
      viewport.height / 2 - center.dy * scale,
      0,
      1,
    )
    ..scaleByDouble(scale, scale, scale, 1);
}

/// Creates and disposes a viewport controller for the current hook.
GraphViewportController useGraphViewportController({
  required TickerProvider tickerProvider,
  required Matrix4 initialTransform,
}) {
  final controller = useMemoized(
    () => GraphViewportController(
      tickerProvider: tickerProvider,
      initialTransform: initialTransform,
    ),
  );
  useEffect(() => controller.dispose, [controller]);
  return controller;
}
