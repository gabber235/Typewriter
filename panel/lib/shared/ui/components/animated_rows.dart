import "package:typewriter_panel/typewriter_panel.dart";

/// One row of an animated collection, in the order the rows are shown.
class AnimatedRow<R> {
  AnimatedRow({required this.index, required this.animation, this.controller});

  /// The row's logical index among the rows that have not been removed.
  int index;

  /// How many rows further down it was before the last new order, or 0.
  int cameFrom = 0;
  Animation<double> animation;

  /// Moves the row in and out, or null for one that was there from the start. It
  /// stays after the row arrived, since letting it go would build all rows again.
  AnimationController? controller;
  bool outgoing = false;

  /// Builds the row while it leaves, since its data is already gone.
  R Function(BuildContext context, Animation<double> animation)? removedBuilder;
}

/// The rows of an animated collection and the animations that move them in and
/// out. Row indices are logical active indices: a row that is leaving stays in
/// [rows] until its reverse animation completes, without taking up an index.
///
/// The state owns every controller. Each one is disposed exactly once, by the
/// animation that finishes it or by [dispose], whichever comes first. The two
/// can meet in one frame: the web engine runs a frame's two halves without
/// flushing microtasks between them, so the collection can leave the tree after
/// an animation ended and before the code awaiting that animation runs.
mixin AnimatedRows<W extends StatefulWidget, R> on TickerProviderStateMixin<W> {
  /// Every row on screen, with leaving rows where they were.
  @protected
  final List<AnimatedRow<R>> rows = [];

  /// Drives everything that moves here.
  @protected
  TickerProvider get clock => this;

  late final _ownGlide = RowGlide(vsync: clock);

  /// Carries rows to their new place after [reorderItems].
  @protected
  RowGlide get glide => _ownGlide;

  /// How long the first rows take to come. None of them moves when it is zero.
  @protected
  Duration get initialArrival => Duration.zero;

  /// The most rows that arrive one by one. More of them do not fit a window.
  static const mostArrivals = 12;
  bool _disposed = false;

  /// The number of rows the collection starts with.
  @protected
  int get initialRowCount;

  @override
  void initState() {
    super.initState();
    for (var index = 0; index < initialRowCount; index++) {
      final arrives = initialArrival > Duration.zero && index < mostArrivals;
      final controller = arrives
          ? AnimationController(duration: initialArrival, vsync: clock)
          : null;
      rows.add(
        AnimatedRow(
          index: index,
          animation: controller ?? kAlwaysCompleteAnimation,
          controller: controller,
        ),
      );
      if (controller != null) unawaited(controller.forward());
    }
  }

  /// Inserts an active row at [index] and animates it in.
  ///
  /// The builder receives the new logical index. A still animating outgoing row
  /// does not consume an active index.
  void insertItem(
    int index, {
    Duration duration = const Duration(milliseconds: 300),
  }) {
    assert(index >= 0 && index <= _activeCount);
    final controller = AnimationController(duration: duration, vsync: clock);
    final visualIndex = _visualIndexForInsertion(index);
    setState(() {
      rows.insert(
        visualIndex,
        AnimatedRow(
          index: index,
          animation: controller,
          controller: controller,
        ),
      );
      _reindexActiveRows();
    });
    unawaited(controller.forward());
  }

  /// Removes the active row at [index], keeping [builder] alive for the reverse
  /// animation.
  void removeItem(
    int index,
    R Function(BuildContext context, Animation<double> animation) builder, {
    Duration duration = const Duration(milliseconds: 300),
  }) {
    assert(index >= 0 && index < _activeCount);
    final row = rows.firstWhere((row) => !row.outgoing && row.index == index);
    final controller =
        (row.controller ?? AnimationController(value: 1, vsync: clock))
          ..duration = duration;
    setState(() {
      row
        ..outgoing = true
        ..removedBuilder = builder
        ..controller = controller
        ..animation = controller;
      _reindexActiveRows();
    });
    controller.reverse().then<void>((_) {
      if (_disposed || !rows.contains(row)) return;
      setState(() => rows.remove(row));
      controller.dispose();
    });
  }

  /// Puts the active rows in a new [order], in which each number is the index a
  /// row has now, and lets them glide there. Rows that are leaving stay where
  /// they are.
  void reorderItems(List<int> order, {Duration duration = RowTransition.move}) {
    final active = rows.where((row) => !row.outgoing).toList();
    assert(order.length == active.length);
    var next = 0;
    setState(() {
      for (final (place, row) in rows.indexed) {
        if (!row.outgoing) rows[place] = active[order[next++]];
      }
      _reindexActiveRows();
      for (final (now, was) in order.indexed) {
        active[was].cameFrom = was - now;
      }
    });
    glide.start(duration);
  }

  int get _activeCount => rows.where((row) => !row.outgoing).length;

  int _visualIndexForInsertion(int index) {
    var activeIndex = 0;
    for (var visualIndex = 0; visualIndex < rows.length; visualIndex++) {
      if (rows[visualIndex].outgoing) continue;
      if (activeIndex == index) return visualIndex;
      activeIndex++;
    }
    return rows.length;
  }

  void _reindexActiveRows() {
    var index = 0;
    for (final row in rows) {
      if (row.outgoing) continue;
      row.index = index++;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final row in rows) {
      row.controller?.dispose();
    }
    _ownGlide.dispose();
    super.dispose();
  }
}

/// Builds one active row of an [SliverAnimatedRows]. The animation is complete
/// for settled rows and runs forward for inserted rows.
typedef SliverAnimatedRowBuilder = Widget Function(
  BuildContext context,
  int index,
  Animation<double> animation,
);

/// A sliver list that animates rows in and out, the sliver form of
/// [AnimatedTable].
///
/// Flutter's `SliverAnimatedList` is not used because it disposes a finished
/// row's controller a second time when the list leaves the tree in that frame
/// (flutter/flutter#192533); see [AnimatedRows]. Callers own the data source and keep it consistent with
/// the state methods.
class SliverAnimatedRows extends StatefulWidget {
  const SliverAnimatedRows({
    required this.initialItemCount,
    required this.itemBuilder,
    this.initialArrival = Duration.zero,
    this.glide,
    super.key,
  }) : assert(initialItemCount >= 0);

  final int initialItemCount;
  final SliverAnimatedRowBuilder itemBuilder;

  /// How long the rows it starts with take to come.
  final Duration initialArrival;

  /// Moves the rows of several lists as one, or null for a list on its own.
  final RowGlide? glide;

  @override
  SliverAnimatedRowsState createState() => SliverAnimatedRowsState();
}

class SliverAnimatedRowsState extends State<SliverAnimatedRows>
    with TickerProviderStateMixin, AnimatedRows<SliverAnimatedRows, Widget> {
  @override
  int get initialRowCount => widget.initialItemCount;

  @override
  Duration get initialArrival => widget.initialArrival;

  @override
  RowGlide get glide => widget.glide ?? super.glide;

  @override
  late final TickerProvider clock = widget.initialArrival > Duration.zero
      ? SteadyTickers(this)
      : this;

  /// How many of the first rows are built, or null for all of them. One more
  /// comes with each frame, or a few when frames are far apart. That keeps every
  /// frame short, so what opens around the list does not stand still.
  late int? _ready = widget.initialArrival > Duration.zero ? 0 : null;

  /// More than anyone sees, also in a high window.
  static const _mostVisible = 24;

  @override
  void initState() {
    super.initState();
    if (_ready != null) _buildMore();
  }

  /// The longest time between two frames that brings only one row.
  static const _frame = Duration(milliseconds: 50);
  Duration? _lastFrame;

  void _buildMore() => WidgetsBinding.instance.addPostFrameCallback((now) {
    if (!mounted) return;
    final passed = now - (_lastFrame ?? now);
    _lastFrame = now;
    final more = 1 + 2 * (passed.inMicroseconds ~/ _frame.inMicroseconds);
    final ready = _ready! + more;
    final all = ready >= min(rows.length, _mostVisible);
    _addsRows = true;
    setState(() => _ready = all ? null : ready);
    // The rows it has stay the same, so nothing else tells the list that there
    // are more, and it would end at the last one it knows.
    context.findRenderObject()?.markNeedsLayout();
    if (!all) _buildMore();
  });

  /// Whether the next build only adds rows, so the ones before them stay as they
  /// are.
  bool _addsRows = false;

  /// The rows as they were built last.
  final _built = <AnimatedRow<Widget>, Widget>{};

  Widget _buildRow(BuildContext context, int visualIndex) {
    final row = rows[visualIndex];
    return _built[row] ??= _newRow(context, row);
  }

  Widget _newRow(BuildContext context, AnimatedRow<Widget> row) => Gliding(
    key: ObjectKey(row),
    glide: glide,
    cameFrom: row.cameFrom,
    stays: row.outgoing && widget.glide != null,
    // Inside of what moves, so moving a row does not draw it again.
    child: RepaintBoundary(
      child: row.outgoing
          ? row.removedBuilder!(context, row.animation)
          : Rises(child: widget.itemBuilder(context, row.index, row.animation)),
    ),
  );

  int? _placeOf(Key key) {
    final place = rows.indexWhere((row) => ObjectKey(row) == key);
    return place < 0 || place >= (_ready ?? rows.length) ? null : place;
  }

  @override
  Widget build(BuildContext context) {
    if (!_addsRows) _built.clear();
    _addsRows = false;
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        _buildRow,
        childCount: min(rows.length, _ready ?? rows.length),
        findChildIndexCallback: _placeOf,
        addRepaintBoundaries: false,
      ),
    );
  }
}

/// Drives the rows of one collection from where they were to where they are.
///
/// Each row moves like something on a spring that never swings past its place.
/// It keeps the speed it has when the order changes again on the way.
final class RowGlide extends ChangeNotifier {
  RowGlide({required TickerProvider vsync})
    : _controller = AnimationController(vsync: vsync, value: 1) {
    _controller.addListener(notifyListeners);
  }

  final AnimationController _controller;

  /// Counts the times rows were put in a new order.
  int _round = 0;

  /// How firmly a row is pulled to its place. After the whole duration less
  /// than a thousandth of the way is left.
  static const _pull = 9.5;

  bool get _runs => _controller.value < 1;
  double get _length =>
      _controller.duration!.inMicroseconds / Duration.microsecondsPerSecond;
  double get _firmness => _pull / _length;

  /// Where a row is that started [from] its place with [speed], and how fast it
  /// goes now.
  ({double shift, double speed}) _at({
    required double from,
    required double speed,
  }) {
    if (!_runs) return (shift: 0, speed: 0);
    final time = _controller.value * _length;
    final push = speed + _firmness * from;
    final rest = exp(-_firmness * time);
    return (
      shift: (from + push * time) * rest,
      speed: (speed - _firmness * push * time) * rest,
    );
  }

  void start(Duration duration) {
    _round++;
    _controller.duration = duration;
    if (duration == Duration.zero) {
      _controller.value = 1;
    } else {
      unawaited(_controller.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

/// Paints [child] on its way from its last place among the rows to its new one.
///
/// Its layout is in the new place at once, so nothing around it waits.
class Gliding extends SingleChildRenderObjectWidget {
  const Gliding({
    required this.glide,
    required super.child,
    this.cameFrom = 0,
    this.stays = false,
    super.key,
  });

  final RowGlide glide;

  /// How many rows further down it was, for one that comes from outside of what
  /// was built and so has no place to start from.
  final int cameFrom;

  /// Whether it is on its way out, so it stays where it was last seen.
  final bool stays;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGliding(glide, cameFrom: cameFrom)..stays = stays;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGliding)
        ..glide = glide
        ..stays = stays;
}

class _RenderGliding extends RenderProxyBox {
  _RenderGliding(this._glide, {required int cameFrom})
    : _round = _glide._round,
      _cameFrom = _glide._runs ? cameFrom : 0;

  RowGlide _glide;
  RowGlide get glide => _glide;
  set glide(RowGlide value) {
    if (_glide == value) return;
    if (attached) {
      _glide.removeListener(_moved);
      value.addListener(_moved);
    }
    _glide = value;
    _round = value._round;
    _start(0);
    markNeedsPaint();
  }

  int _round;

  /// The rows between where it comes from and its place, until it is painted.
  int _cameFrom;

  /// Where it was when the order changed, until its new place is known.
  double? _startedAt;

  /// How far above or below its new place this round started, and how fast.
  double _from = 0;
  double _fromSpeed = 0;

  double _shift = 0;
  double _speed = 0;

  bool _stays = false;
  bool get stays => _stays;
  set stays(bool value) {
    if (_stays == value) return;
    _stays = value;
    markNeedsPaint();
  }

  /// Where the collection put the row, whatever is scrolled. In a scroll view
  /// that is counted from its start, so rows also glide when another collection
  /// above theirs grows.
  double? get _place {
    var inside = 0.0;
    for (RenderObject? node = this; node != null; node = node.parent) {
      if (node is RenderSliver) {
        return node.constraints.precedingScrollExtent + inside;
      }
      switch (node.parentData) {
        case SliverMultiBoxAdaptorParentData(:final layoutOffset):
          if (layoutOffset == null) return null;
          inside = layoutOffset;
        case TableCellParentData(:final offset):
          return offset.dy;
      }
    }
    return null;
  }

  void _start(double from, {double speed = 0}) {
    _from = from;
    _fromSpeed = speed;
    _follow();
  }

  void _follow() {
    final now = _stays
        ? (shift: _from, speed: 0.0)
        : _glide._at(from: _from, speed: _fromSpeed);
    _shift = now.shift;
    _speed = now.speed;
  }

  void _moved() {
    if (_round != _glide._round) {
      // The new order is not laid out yet, so this is still the old place. What
      // was painted last does not tell, since a row that is only pushed along
      // is not painted again.
      _round = _glide._round;
      final place = _place;
      _startedAt = place == null ? null : place + _shift;
      _fromSpeed = _speed;
    } else if (_startedAt == null) {
      _follow();
    }
    markNeedsPaint();
    // A screen reader needs only the place where it ends.
    if (!_glide._runs) markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _glide.addListener(_moved);
  }

  @override
  void detach() {
    _glide.removeListener(_moved);
    super.detach();
  }

  void _findStart() {
    final place = _place;
    if (_startedAt case final started? when place != null) {
      _startedAt = null;
      _start(started - place, speed: _fromSpeed);
    } else if (_cameFrom != 0) {
      _start(_cameFrom * size.height);
    }
    _cameFrom = 0;
  }

  /// How strongly it steps back. Two rows that pass each other cannot both be
  /// read, so the one on its way down gets faint, the more the faster it goes.
  double get _passing {
    if (_stays || _speed <= 0 || size.isEmpty) return 0;
    return Curves.easeInOut.transform(
      clampDouble(_speed / (size.height * _glide._firmness * 0.6), 0, 1),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _findStart();
    final at = offset + Offset(0, _shift);
    final passing = _passing;
    if (passing < 0.01) {
      layer = null;
      return super.paint(context, at);
    }
    layer = context.pushOpacity(
      at,
      (255 * (1 - 0.65 * passing)).round(),
      super.paint,
      oldLayer: layer as OpacityLayer?,
    );
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.translateByDouble(0, _shift, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: Offset(0, _shift),
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );
}
