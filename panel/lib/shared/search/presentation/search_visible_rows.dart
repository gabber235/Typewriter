import "package:typewriter_panel/typewriter_panel.dart";

/// Knows which rows of a result list are on screen.
///
/// The list builds rows only around its viewport and each wraps itself in a
/// [SearchRowSlot], so asking costs as much as is on screen, however long the
/// list is.
final class SearchVisibleRows {
  final _slots = <_SearchRowSlotState>{};
  double _rowExtent = 56;

  /// The usual height of a result, for rows that are not loaded.
  double get rowExtent => _rowExtent;

  /// The row of result [id], or null while the list has not built it.
  BuildContext? contextOf(String id) => _slots
      .firstWhereOrNull((slot) => !slot.widget.isGap && slot.widget.id == id)
      ?.context;

  /// The IDs of the results and gaps on screen. Ask after layout.
  Set<String> measure() {
    final visible = <String>{};
    final heights = <double>[];
    for (final slot in _slots) {
      final height = slot.visibleHeight;
      if (height == null) continue;
      visible.add(slot.widget.id);
      if (!slot.widget.isGap) heights.add(height);
    }
    if (heights.isNotEmpty) _rowExtent = heights.average;
    return visible;
  }
}

/// One row of a result list that [rows] can find on screen by [id].
class SearchRowSlot extends StatefulWidget {
  const SearchRowSlot({
    required this.id,
    required this.rows,
    required this.child,
    this.isGap = false,
    super.key,
  });

  final String id;
  final SearchVisibleRows rows;

  /// Whether the row stands for a result that is not loaded.
  final bool isGap;
  final Widget child;

  @override
  State<SearchRowSlot> createState() => _SearchRowSlotState();
}

class _SearchRowSlotState extends State<SearchRowSlot> {
  @override
  void initState() {
    super.initState();
    widget.rows._slots.add(this);
  }

  @override
  void dispose() {
    widget.rows._slots.remove(this);
    super.dispose();
  }

  /// The row's height, or null while no part of it is on screen.
  double? get visibleHeight {
    var node = context.findRenderObject();
    while (node != null && node.parent is! RenderSliverMultiBoxAdaptor) {
      node = node.parent;
    }
    if (node is! RenderBox || !node.hasSize) return null;
    final data = node.parentData! as SliverMultiBoxAdaptorParentData;
    if (data.keptAlive || data.layoutOffset == null) return null;

    final list = node.parent! as RenderSliverMultiBoxAdaptor;
    final top = list.childMainAxisPosition(node);
    final shown =
        top < list.constraints.remainingPaintExtent &&
        top + node.size.height > 0;
    return shown ? node.size.height : null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
