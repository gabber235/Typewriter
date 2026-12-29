import "package:typewriter_panel/typewriter_panel.dart";

/// Tells the order of the items in a list, as a person sees it.
///
/// Every [Selector] in [child] then selects like a list of files: Shift takes
/// the whole range, also over items that are not built, and select all takes
/// the group a person is in, and once more every group. Put it around anything
/// that shows [SelectableIdentifier]s one after the other. A canvas has no
/// order, so it goes without.
class SelectionOrder extends ConsumerWidget {
  const SelectionOrder({required this.groups, required this.child, super.key});

  /// The items under each heading, from top to bottom and in a grid row by row.
  final List<List<SelectableIdentifier>> groups;
  final Widget child;

  /// The items around [context] in order, or none where they have no order.
  static List<SelectableIdentifier> of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_OrderScope>()?.items ?? const [];

  void _selectAll(WidgetRef ref) {
    final selected = ref.read(selectionProvider);
    final items = groups.flattened.toList();
    final here = SelectableScope.primaryFocusedId() ?? selected.lastOrNull;
    final group = groups.firstWhereOrNull((group) => group.contains(here));
    final whole = group == null || selected.toSet().containsAll(group)
        ? items
        : group;
    if (whole.isNotEmpty) {
      ref.read(selectionProvider.notifier).selectAll(whole);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _OrderScope(
    items: groups.flattened.toList(growable: false),
    child: ManagedActionSet(
      shortcuts: [
        // Somebody who types means the text.
        if (ref.watch(selectionShortcutsEnabledProvider))
          ActionShortcut(
            command: ItemCommands.selectAll,
            priority: 1,
            onInvoke: _selectAll,
          ),
      ],
      child: child,
    ),
  );
}

class _OrderScope extends InheritedWidget {
  const _OrderScope({required this.items, required super.child});

  final List<SelectableIdentifier> items;

  // It is only read when a person clicks or presses a key.
  @override
  bool updateShouldNotify(_OrderScope oldWidget) => false;
}

/// Lets a click beside the items of a page clear the selection.
class ClearsSelection extends ConsumerWidget {
  const ClearsSelection({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    onTap: () {
      final adds =
          HeldCommands.selectRange.isHeld || HeldCommands.selectOne.isHeld;
      if (adds || ref.read(selectionProvider).isEmpty) return;
      ref.read(selectionProvider.notifier).clear();
    },
    child: child,
  );
}

/// Lets the mouse select by dragging over the items in the list [child], which
/// goes along at its edges.
///
/// The drag begins on an item and reaches as with Shift. Use it below a
/// [SelectionOrder], and not where the items themselves can be dragged.
class DragToSelect extends ConsumerStatefulWidget {
  const DragToSelect({required this.scroll, required this.child, super.key});

  final ScrollController scroll;
  final Widget child;

  @override
  ConsumerState<DragToSelect> createState() => _DragToSelectState();
}

class _DragToSelectState extends ConsumerState<DragToSelect>
    with SingleTickerProviderStateMixin {
  /// Scrolls while the pointer is at an edge.
  late final Ticker _edges = createTicker(_scrollOn);
  Duration _last = Duration.zero;
  Offset _pointer = Offset.zero;
  bool _selects = false;

  /// How near to an edge the list begins to go along.
  static const _edge = 28.0;

  /// How much faster it goes for each pixel the pointer is further out.
  static const _pace = 14.0;

  SelectableIdentifier? _itemAt(Offset place) =>
      SelectableScope.nearest(place, among: SelectionOrder.of(context).toSet());

  void _start(DragStartDetails details) {
    final item = _itemAt(details.globalPosition);
    _selects =
        item != null &&
        (SelectableScope.placeOf(item)?.contains(details.globalPosition) ??
            false);
    if (!_selects) return;
    ref
        .read(selectionProvider.notifier)
        .pressToDrag(item!, order: SelectionOrder.of(context));
    _follow(details.globalPosition);
  }

  void _follow(Offset pointer) {
    if (!_selects || !mounted) return;
    _pointer = pointer;
    _reach();
    if (_pastEdge != 0 && !_edges.isActive) {
      _last = Duration.zero;
      unawaited(_edges.start());
    }
  }

  /// How far the pointer is past the edge of the list, less than 0 at the top.
  double get _pastEdge {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.globalToLocal(_pointer).dy;
    return min(0, at - _edge) + max(0, at - box.size.height + _edge);
  }

  void _scrollOn(Duration now) {
    final passed =
        (now - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = now;
    final position = widget.scroll.position;
    final to = clampDouble(
      position.pixels +
          clampDouble(_pastEdge, -3 * _edge, 3 * _edge) * _pace * passed,
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (to == position.pixels && passed > 0) return _edges.stop();
    position.jumpTo(to);
    _reach();
  }

  void _reach() {
    final item = _itemAt(_pointer);
    if (item == null || !mounted) return;
    if (item == ref.read(selectionProvider).lastOrNull) return;
    ref
        .read(selectionProvider.notifier)
        .reach(item, order: SelectionOrder.of(context));
  }

  void _end() {
    _edges.stop();
    if (!_selects) return;
    _reach();
    _selects = false;
    // The keys go on from where the pointer stopped.
    if (_itemAt(_pointer) case final item?) {
      SelectableScope.focus(item, stays: true);
    }
  }

  @override
  void dispose() {
    _edges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    // A finger scrolls the list.
    supportedDevices: const {PointerDeviceKind.mouse},
    excludeFromSemantics: true,
    // From where the button went down, not where it began to move.
    dragStartBehavior: DragStartBehavior.down,
    onPanStart: _start,
    onPanUpdate: (details) => _follow(details.globalPosition),
    onPanEnd: (_) => _end(),
    onPanCancel: _end,
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        // Everywhere else the mouse can drag a list along.
        dragDevices: PointerDeviceKind.values
            .where((device) => device != PointerDeviceKind.mouse)
            .toSet(),
      ),
      child: widget.child,
    ),
  );
}
