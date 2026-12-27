import "package:typewriter_panel/typewriter_panel.dart";

/// One row of an animated collection, in the order the rows are shown.
class AnimatedRow<R> {
  AnimatedRow({required this.index, required this.animation, this.controller});

  /// The row's logical index among the rows that have not been removed.
  int index;
  Animation<double> animation;

  /// The controller while the row animates; null once it has settled.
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

  /// Carries rows to their new place after [reorderItems].
  @protected
  late final RowGlide glide = RowGlide(vsync: this);
  bool _disposed = false;

  /// The number of rows the collection starts with.
  @protected
  int get initialRowCount;

  @override
  void initState() {
    super.initState();
    for (var index = 0; index < initialRowCount; index++) {
      rows.add(AnimatedRow(index: index, animation: kAlwaysCompleteAnimation));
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
    final controller = AnimationController(duration: duration, vsync: this);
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
    controller.forward().then<void>((_) {
      if (_disposed || !rows.any((row) => row.controller == controller)) return;
      setState(() {
        rows.firstWhere((row) => row.controller == controller)
          ..animation = kAlwaysCompleteAnimation
          ..controller = null;
      });
      controller.dispose();
    });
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
        row.controller ??
        AnimationController(duration: duration, value: 1, vsync: this);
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
  void reorderItems(
    List<int> order, {
    Duration duration = const Duration(milliseconds: 420),
  }) {
    final active = rows.where((row) => !row.outgoing).toList();
    assert(order.length == active.length);
    var next = 0;
    setState(() {
      for (final (place, row) in rows.indexed) {
        if (!row.outgoing) rows[place] = active[order[next++]];
      }
      _reindexActiveRows();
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
    glide.dispose();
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
    super.key,
  }) : assert(initialItemCount >= 0);

  final int initialItemCount;
  final SliverAnimatedRowBuilder itemBuilder;

  @override
  SliverAnimatedRowsState createState() => SliverAnimatedRowsState();
}

class SliverAnimatedRowsState extends State<SliverAnimatedRows>
    with TickerProviderStateMixin, AnimatedRows<SliverAnimatedRows, Widget> {
  @override
  int get initialRowCount => widget.initialItemCount;

  Widget _buildRow(BuildContext context, int visualIndex) {
    final row = rows[visualIndex];
    return Gliding(
      key: ObjectKey(row),
      glide: glide,
      child: row.outgoing
          ? row.removedBuilder!(context, row.animation)
          : widget.itemBuilder(context, row.index, row.animation),
    );
  }

  int? _placeOf(Key key) {
    final place = rows.indexWhere((row) => ObjectKey(row) == key);
    return place < 0 ? null : place;
  }

  @override
  Widget build(BuildContext context) => SliverList(
    delegate: SliverChildBuilderDelegate(
      _buildRow,
      childCount: rows.length,
      findChildIndexCallback: _placeOf,
    ),
  );
}

/// Drives the rows of one collection from where they were to where they are.
final class RowGlide extends ChangeNotifier {
  RowGlide({required TickerProvider vsync})
    : _controller = AnimationController(vsync: vsync, value: 1) {
    _controller.addListener(notifyListeners);
  }

  final AnimationController _controller;

  /// Counts the times rows were put in a new order.
  int _round = 0;

  double get _left => 1 - Curves.easeInOutCubic.transform(_controller.value);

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
  const Gliding({required this.glide, required super.child, super.key});

  final RowGlide glide;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGliding(glide);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGliding).glide = glide;
}

class _RenderGliding extends RenderProxyBox {
  _RenderGliding(this._glide) : _round = _glide._round;

  RowGlide _glide;
  RowGlide get glide => _glide;
  set glide(RowGlide value) {
    if (_glide == value) return;
    if (attached) {
      _glide.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _glide = value;
    _round = value._round;
    _from = 0;
    markNeedsPaint();
  }

  int _round;

  /// How far above or below its new place this round started.
  double _from = 0;

  /// Where it was painted last.
  double? _seen;

  double get _shift => _from * _glide._left;

  /// Where the collection put the row, whatever is scrolled.
  double? get _place {
    for (RenderObject? node = this; node != null; node = node.parent) {
      switch (node.parentData) {
        case SliverMultiBoxAdaptorParentData(:final layoutOffset):
          return layoutOffset;
        case TableCellParentData(:final offset):
          return offset.dy;
      }
    }
    return null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _glide.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _glide.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final place = _place;
    if (_round != _glide._round) {
      _round = _glide._round;
      final seen = _seen;
      _from = seen == null || place == null ? 0 : seen - place;
    }
    if (place != null) _seen = place + _shift;
    final at = offset + Offset(0, _shift);
    // Two rows that pass each other cannot both be read. The one on its way
    // down steps back.
    final passing = _from < 0 ? sin(pi * _glide._left) : 0.0;
    if (passing < 0.01) {
      layer = null;
      return super.paint(context, at);
    }
    layer = context.pushOpacity(
      at,
      (255 * (1 - 0.75 * passing)).round(),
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
