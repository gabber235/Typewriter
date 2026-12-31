import "package:typewriter_panel/typewriter_panel.dart";

/// Chooses one month or year out of all of them.
///
/// The choices are numbered through and never end: walking past the last row
/// brings up the next ones. A person opens it to choose, so the keyboard is
/// inside at once. Escape goes back through [onLeave] without a choice.
class DateTimeCalendarSelectionGrid extends StatefulWidget {
  const DateTimeCalendarSelectionGrid({
    required this.label,
    required this.nameOf,
    required this.find,
    required this.selected,
    required this.looking,
    required this.highest,
    required this.columns,
    required this.onLook,
    required this.onSelected,
    required this.onLeave,
    this.lowest = 0,
    this.byPage = false,
    super.key,
  });

  static const rows = 4;

  final String label;
  final String Function(int number) nameOf;

  /// Finds the choice nearest to [looking] that a person means with what they
  /// typed so far, or null when nothing is called so.
  final int? Function(String typed) find;
  final int selected;

  /// The choice a person is at, which [onLook] moves.
  final int looking;
  final int lowest;
  final int highest;
  final int columns;

  /// Whether it only rests on whole pages, such as the months of one year.
  final bool byPage;
  final ValueChanged<int> onLook;
  final ValueChanged<int> onSelected;
  final VoidCallback onLeave;

  @override
  State<DateTimeCalendarSelectionGrid> createState() =>
      _DateTimeCalendarSelectionGridState();
}

class _DateTimeCalendarSelectionGridState
    extends State<DateTimeCalendarSelectionGrid> {
  static const _height = 43.0;
  static const _rows = DateTimeCalendarSelectionGrid.rows;

  /// The choice a person is at. Keys may come faster than frames, so it is not
  /// read from the widget.
  late int _looking = widget.looking;

  /// The first row in view. It starts with earlier ones above, so it is clear
  /// that there are more.
  late int _first = _inside(widget.looking ~/ widget.columns - 1);

  /// What a person typed so far.
  var _typed = "";

  bool _type(String typed) {
    final found = typed.isEmpty ? _looking : widget.find(typed);
    if (found == null || found < widget.lowest || found > widget.highest) {
      return false;
    }
    setState(() => _typed = typed);
    if (found != _looking) _lookAt(found);
    return true;
  }

  int get _page => _rows * widget.columns;

  int _inside(int row) => widget.byPage
      ? _looking ~/ _page * _rows
      : row.clamp(
          widget.lowest ~/ widget.columns,
          max(0, widget.highest ~/ widget.columns - _rows + 1),
        );

  @override
  void didUpdateWidget(covariant DateTimeCalendarSelectionGrid old) {
    super.didUpdateWidget(old);
    _looking = widget.looking;
    if (old.looking == _looking) return;
    final row = _looking ~/ widget.columns;
    _first = _inside(_first.clamp(row - _rows + 1, row));
  }

  void _lookAt(int number) {
    _looking = number.clamp(widget.lowest, widget.highest);
    widget.onLook(_looking);
  }

  void _move(TraversalDirection direction) {
    final bigger = HeldCommands.biggerSteps.isHeld;
    final next =
        _looking +
        switch (direction) {
          TraversalDirection.left => bigger ? -_page : -1,
          TraversalDirection.right => bigger ? _page : 1,
          TraversalDirection.up => bigger ? -_page : -widget.columns,
          TraversalDirection.down => bigger ? _page : widget.columns,
        };
    if (next >= widget.lowest && next <= widget.highest) _lookAt(next);
  }

  void _scrolled(int steps) {
    if (widget.byPage) return _lookAt(_looking + steps * _page);
    setState(() => _first = _inside(_first + steps));
  }

  Widget _cell(int number, {required bool focused}) {
    if (number < widget.lowest || number > widget.highest) {
      return const SizedBox.shrink();
    }
    final name = widget.nameOf(number);
    return CalendarCell(
      label: name,
      typed: _typed.isEmpty
          ? null
          : name.toLowerCase().startsWith(_typed)
          ? _typed.length
          // A month typed as its number has no letters to mark.
          : number == _looking
          ? null
          : 0,
      selected: number == widget.selected,
      focused: focused && number == _looking,
      onPressed: () => widget.onSelected(number),
    );
  }

  @override
  Widget build(BuildContext context) => FocusBlock(
    entersAtOnce: true,
    onMove: _move,
    onActivate: () => widget.onSelected(_looking),
    onLeave: widget.onLeave,
    onTyped: _type,
    shortcuts: [
      for (final (command, number) in [
        (FieldCommands.first, () => _first * widget.columns),
        (FieldCommands.last, () => _first * widget.columns + _page - 1),
        (FieldCommands.bigStepUp, () => _looking - _page),
        (FieldCommands.bigStepDown, () => _looking + _page),
      ])
        ActionShortcut(
          command: command,
          priority: 0,
          show: false,
          onInvoke: (_) => _lookAt(number()),
        ),
    ],
    builder: (context, focus, enter) => Semantics(
      container: true,
      explicitChildNodes: true,
      focusable: true,
      focused: focus != BlockFocus.away,
      label: widget.label,
      value: widget.nameOf(_looking),
      hint:
          "Use the direction keys to move, or type a name, and Enter to select",
      child: SlidingRows(
        first: _first,
        shown: _rows,
        height: _height,
        scrollStep: widget.byPage ? 120 : _height,
        onScrolled: _scrolled,
        row: (row) => SizedBox(
          height: _height,
          child: Row(
            spacing: context.spacing.space1,
            children: [
              for (var column = 0; column < widget.columns; column++)
                Expanded(
                  child: _cell(
                    row * widget.columns + column,
                    focused: focus == BlockFocus.inside,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
