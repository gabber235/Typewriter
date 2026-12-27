import "package:typewriter_panel/typewriter_panel.dart";

/// Rows a person can put in another order, by dragging one or from the
/// keyboard. The others make room while one is over them, so it is clear where
/// it will land before it is let go.
///
/// The rows bring their own drag, whose data is a [T].
class SortableRows<T extends Object> extends StatefulWidget {
  const SortableRows({
    required this.rows,
    required this.onMove,
    this.dragged,
    super.key,
  });

  /// The rows in order. Their keys say which is which.
  final List<({Key key, Widget child})> rows;

  /// Moves the row at one place to another, counted without the row itself.
  /// Null while the order cannot change.
  final void Function(int from, int to)? onMove;

  /// Which row a drag holds and where the pointer is, or null for one that is
  /// not of these rows.
  final ({int row, Offset pointer})? Function(T data)? dragged;

  @override
  State<SortableRows<T>> createState() => _SortableRowsState<T>();
}

class _SortableRowsState<T extends Object> extends State<SortableRows<T>> {
  final _places = <Key, GlobalKey>{};

  /// The row being dragged over the others and where it would land.
  ({int from, int to})? _over;

  RenderBox? _box(int row) =>
      _places[widget.rows[row].key]?.currentContext?.findRenderObject()
          as RenderBox?;

  void _hover(T data) {
    final drag = widget.dragged?.call(data);
    if (drag == null) return _leave();
    // The rows count from where they rest, not from where they made room.
    var to = 0;
    for (var row = 0; row < widget.rows.length; row++) {
      final box = _box(row);
      if (row == drag.row || box == null) continue;
      // A row makes way as soon as the pointer touches it.
      final near = row < drag.row ? box.size.height : 0.0;
      if (box.localToGlobal(Offset(0, near)).dy <= drag.pointer.dy) to++;
    }
    final over = (from: drag.row, to: to);
    if (over != _over) setState(() => _over = over);
  }

  void _leave() {
    if (_over != null) setState(() => _over = null);
  }

  void _drop(T data) {
    // The drag tells where it is after it moved, so this is its last place.
    _hover(data);
    final over = _over;
    _leave();
    if (over != null && over.from != over.to) {
      widget.onMove?.call(over.from, over.to);
    }
  }

  /// How far the row at [row] makes way, in pixels.
  double _shift(int row) {
    final over = _over;
    if (over == null) return 0;
    final height = _box(over.from)?.size.height ?? 0;
    if (row == over.from) {
      var way = 0.0;
      for (
        var other = min(over.from, over.to);
        other <= max(over.from, over.to);
        other++
      ) {
        if (other != over.from) way += _box(other)?.size.height ?? 0;
      }
      return over.to < over.from ? -way : way;
    }
    final before = row > over.from ? row - 1 : row;
    if (row > over.from && before < over.to) return -height;
    if (row < over.from && before >= over.to) return height;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    _places.removeWhere((key, _) => !widget.rows.any((row) => row.key == key));
    final move = widget.onMove;
    final over = _over;
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, row) in widget.rows.indexed)
          KeyedSubtree(
            key: _places.putIfAbsent(row.key, GlobalKey.new),
            child: _MakesWay(
              by: _shift(index),
              animated: over != null,
              child: RegisteredActionShortcuts(
                shortcuts: [
                  if (move != null && widget.rows.length > 1) ...[
                    ActionShortcut(
                      command: FieldCommands.moveEarlier,
                      priority: 0,
                      onInvoke: (_) {
                        if (index > 0) move(index, index - 1);
                      },
                    ),
                    ActionShortcut(
                      command: FieldCommands.moveLater,
                      priority: 0,
                      onInvoke: (_) {
                        if (index < widget.rows.length - 1) {
                          move(index, index + 1);
                        }
                      },
                    ),
                  ],
                ],
                child: row.child,
              ),
            ),
          ),
      ],
    );
    if (move == null || widget.dragged == null) return column;
    return DragTarget<T>(
      onWillAcceptWithDetails: (details) =>
          widget.dragged!(details.data) != null,
      onMove: (details) => _hover(details.data),
      onLeave: (_) => _leave(),
      onAcceptWithDetails: (details) => _drop(details.data),
      builder: (context, _, _) => column,
    );
  }
}

/// Paints [child] aside. It only glides there while a drag asks for room; a new
/// order puts the rows where they already are.
class _MakesWay extends StatelessWidget {
  const _MakesWay({
    required this.by,
    required this.animated,
    required this.child,
  });

  final double by;
  final bool animated;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: by),
    duration: animated && !MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 220)
        : Duration.zero,
    curve: Curves.easeOutCubic,
    child: child,
    builder: (context, by, child) =>
        Transform.translate(offset: Offset(0, by), child: child),
  );
}
