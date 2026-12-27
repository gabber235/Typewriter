import "package:typewriter_panel/typewriter_panel.dart";

/// A selectable calendar navigation item and its accessible label.
typedef DateTimeCalendarChoice = ({int value, String label});

/// Chooses one of the months or years of a calendar.
///
/// A person opens it to choose, so the keyboard is inside at once. Escape goes
/// back through [onLeave] without a choice.
class DateTimeCalendarSelectionGrid extends StatefulWidget {
  const DateTimeCalendarSelectionGrid({
    required this.label,
    required this.items,
    required this.selectedValue,
    required this.columns,
    required this.onSelected,
    required this.onLeave,
    super.key,
  });

  final String label;
  final List<DateTimeCalendarChoice> items;
  final int selectedValue;
  final int columns;
  final ValueChanged<int> onSelected;
  final VoidCallback onLeave;

  @override
  State<DateTimeCalendarSelectionGrid> createState() =>
      _DateTimeCalendarSelectionGridState();
}

class _DateTimeCalendarSelectionGridState
    extends State<DateTimeCalendarSelectionGrid> {
  late int _focusedIndex;

  @override
  void initState() {
    super.initState();
    _focusedIndex = _selectedIndex;
  }

  @override
  void didUpdateWidget(covariant DateTimeCalendarSelectionGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedValue != widget.selectedValue ||
        oldWidget.items != widget.items) {
      _focusedIndex = _selectedIndex;
    }
  }

  int get _selectedIndex {
    final index = widget.items.indexWhere(
      (item) => item.value == widget.selectedValue,
    );
    return index < 0 ? 0 : index;
  }

  void _goTo(int index) {
    setState(() => _focusedIndex = index.clamp(0, widget.items.length - 1));
  }

  void _move(TraversalDirection direction) {
    final next =
        _focusedIndex +
        switch (direction) {
          TraversalDirection.left => -1,
          TraversalDirection.right => 1,
          TraversalDirection.up => -widget.columns,
          TraversalDirection.down => widget.columns,
        };
    if (next >= 0 && next < widget.items.length) _goTo(next);
  }

  @override
  Widget build(BuildContext context) => FocusBlock(
    entersAtOnce: true,
    onMove: _move,
    onActivate: () => widget.onSelected(widget.items[_focusedIndex].value),
    onLeave: widget.onLeave,
    shortcuts: [
      for (final (command, index) in [
        (FieldCommands.first, 0),
        (FieldCommands.last, widget.items.length - 1),
      ])
        ActionShortcut(
          command: command,
          priority: 0,
          show: false,
          onInvoke: (_) => _goTo(index),
        ),
    ],
    builder: (context, focus, enter) => Semantics(
      container: true,
      explicitChildNodes: true,
      focusable: true,
      focused: focus != BlockFocus.away,
      label: widget.label,
      value: widget.items[_focusedIndex].label,
      hint: "Use the direction keys to move and Enter to select",
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: widget.columns,
          mainAxisExtent: 40,
          crossAxisSpacing: context.spacing.space1,
          mainAxisSpacing: context.spacing.space1,
        ),
        itemCount: widget.items.length,
        itemBuilder: (context, index) {
          final item = widget.items[index];
          return CalendarCell(
            label: item.label,
            selected: item.value == widget.selectedValue,
            focused: focus == BlockFocus.inside && index == _focusedIndex,
            onPressed: () => widget.onSelected(item.value),
          );
        },
      ),
    ),
  );
}
