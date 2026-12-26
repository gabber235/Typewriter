import "package:typewriter_panel/typewriter_panel.dart";

/// Keeps the keyboard on the same result while the list around it changes.
///
/// A list builds only the rows around its viewport, so a row that moves far
/// away leaves the tree and takes the focus along. This brings the list and
/// the focus to its new place. It never settles for another result.
final class SearchResultFocus {
  SearchResultFocus({
    required this.results,
    required this.scroll,
    required this.rows,
  });

  /// Far more than reaching a row takes, for a list that keeps changing.
  static const _mostJumps = 20;

  /// The node around the results and their notice. It takes the focus itself
  /// only on the way to a row.
  final FocusNode results;
  final ScrollController scroll;
  final SearchVisibleRows rows;

  /// The result the keyboard is on, or null when it is somewhere else.
  String? get current =>
      results.hasFocus ? _slotOf(FocusManager.instance.primaryFocus)?.id : null;

  /// Whether the notice of a waiting order has the keyboard.
  bool get isOnNotice =>
      results.hasFocus &&
      FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<SearchNewOrderNotice>() !=
          null;

  static SearchRowSlot? _slotOf(FocusNode? node) =>
      node?.context?.findAncestorWidgetOfExactType<SearchRowSlot>();

  FocusNode? _nodeOf(String id) => results.traversalDescendants
      .firstWhereOrNull((node) => _slotOf(node)?.id == id);

  /// Focuses result [id] where the list is, without scrolling. Does nothing
  /// while the list has not built it.
  void restore(String id) {
    final node = _nodeOf(id);
    if (node == null || node.hasFocus) return;
    final offset = scroll.offset;
    node.requestFocus();
    // A row scrolls itself to the middle once it has the focus, which is after
    // this microtask was asked for.
    scheduleMicrotask(() {
      if (scroll.hasClients) scroll.jumpTo(offset);
    });
  }

  /// Focuses result [id] at its place in [order], scrolling there when it is
  /// out of sight. Calls [onLost] when the results no longer hold it. Call it
  /// after layout.
  void follow(
    String? id, {
    required List<SearchTreeRow> order,
    required VoidCallback onLost,
  }) {
    final place = id == null ? -1 : order.indexWhere((row) => row.isResult(id));
    if (place < 0) {
      onLost();
      return;
    }
    _follow(id!, place, order, onLost, jumpsLeft: _mostJumps);
  }

  /// Scrolls just far enough to show result [id], which stands at its place in
  /// [order], and leaves the focus alone. Call it after layout.
  void reveal(String id, {required List<SearchTreeRow> order}) {
    if (!scroll.hasClients) return;
    // The heading above the first result comes along.
    if (order.firstWhereOrNull((row) => row is SearchTreeResultRow)
        case final first? when first.isResult(id)) {
      scroll.jumpTo(0);
      return;
    }
    final place = order.indexWhere((row) => row.isResult(id));
    if (place >= 0) _reveal(id, place, order, jumpsLeft: _mostJumps);
  }

  void _reveal(
    String id,
    int place,
    List<SearchTreeRow> order, {
    required int jumpsLeft,
  }) {
    if (!scroll.hasClients) return;
    if (rows.contextOf(id) case final row?) {
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        unawaited(Scrollable.ensureVisible(row, alignmentPolicy: policy));
      }
      return;
    }
    if (jumpsLeft == 0) return;
    _jumpTowards(place, order);
    WidgetsBinding.instance
      ..addPostFrameCallback(
        (_) => _reveal(id, place, order, jumpsLeft: jumpsLeft - 1),
      )
      ..ensureVisualUpdate();
  }

  void _jumpTowards(int place, List<SearchTreeRow> order) {
    final visible = rows.measure();
    final from = order.indexWhere(
      (row) => row is SearchTreeResultRow && visible.contains(row.result.id),
    );
    final position = scroll.position;
    final target = from < 0
        ? place * rows.rowExtent
        : position.pixels + (place - from) * rows.rowExtent;
    scroll.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  void _follow(
    String id,
    int place,
    List<SearchTreeRow> order,
    VoidCallback onLost, {
    required int jumpsLeft,
  }) {
    final onTheWay = jumpsLeft < _mostJumps;
    // The person went somewhere else meanwhile.
    if (onTheWay && !results.hasPrimaryFocus) {
      results.canRequestFocus = false;
      return;
    }

    final node = _nodeOf(id);
    if (node != null || jumpsLeft == 0 || !scroll.hasClients) {
      results.canRequestFocus = false;
      node == null ? onLost() : _show(id, node);
      return;
    }

    if (!onTheWay) {
      // Otherwise the focus falls back to a result it was on before.
      results
        ..canRequestFocus = true
        ..requestFocus();
    }
    _jumpTowards(place, order);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (results.context == null) return;
        _follow(id, place, order, onLost, jumpsLeft: jumpsLeft - 1);
      })
      ..ensureVisualUpdate();
  }

  /// Focuses the built row, which then scrolls itself into view.
  void _show(String id, FocusNode node) {
    if (!node.hasFocus) {
      node.requestFocus();
    } else if (!rows.measure().contains(id)) {
      unawaited(Scrollable.ensureVisible(node.context!, alignment: 0.5));
    }
  }
}

extension on SearchTreeRow {
  bool isResult(String id) => switch (this) {
    SearchTreeResultRow(:final result) => result.id == id,
    _ => false,
  };
}
