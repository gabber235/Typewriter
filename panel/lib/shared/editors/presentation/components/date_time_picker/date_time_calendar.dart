import "package:typewriter_panel/typewriter_panel.dart";

/// Selects a calendar date while retaining keyboard navigation state locally.
///
/// The keyboard goes into the days first, as into a text field. Inside, the
/// direction keys go from day to day, and with Shift from month to month.
///
/// The caller owns the selected timestamp and receives a new date through
/// [onChanged]. The calendar owns its focused date, visible month, and current
/// navigation level. When the incoming calendar date changes externally, its
/// focused date and visible month reset to that date.
class DateTimeCalendar extends StatefulWidget {
  const DateTimeCalendar({
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.autofocus = false,
    this.selectableDate,
    super.key,
  });

  final bool Function(DateTime)? selectableDate;
  final DateTime value;
  final bool enabled;
  final ValueChanged<DateTime> onChanged;
  final bool autofocus;

  @override
  State<DateTimeCalendar> createState() => _DateTimeCalendarState();
}

class _DateTimeCalendarState extends State<DateTimeCalendar> {
  static const _weekdays = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];

  late DateTime _focusedDate;
  late DateTime _visibleMonth;
  DateTimeCalendarView _view = DateTimeCalendarView.days;

  /// Whether a person came back from choosing a month or a year, and so goes on
  /// with the days.
  var _returned = false;

  @override
  void initState() {
    super.initState();
    _focusedDate = widget.value.calendarDate;
    _visibleMonth = DateTime.utc(widget.value.year, widget.value.month);
  }

  @override
  void didUpdateWidget(covariant DateTimeCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.value.hasSameCalendarDate(widget.value)) {
      _focusedDate = widget.value.calendarDate;
      _visibleMonth = DateTime.utc(widget.value.year, widget.value.month);
    }
  }

  void _focus(DateTime next) {
    setState(() {
      _focusedDate = next;
      _visibleMonth = DateTime.utc(next.year, next.month);
    });
  }

  void _moveMonth(int delta) => _focus(_focusedDate.moveMonth(delta));

  void _selectMonth(int month) {
    _focus(
      DateTime.utc(
        _focusedDate.year,
        month,
        _focusedDate.day.clamp(1, daysInMonth(_focusedDate.year, month)),
      ),
    );
  }

  void _selectYear(int year) {
    _focus(
      DateTime.utc(
        year,
        _focusedDate.month,
        _focusedDate.day.clamp(1, daysInMonth(year, _focusedDate.month)),
      ),
    );
  }

  void _show(DateTimeCalendarView view) {
    setState(() {
      _view = _view == view ? DateTimeCalendarView.days : view;
      _returned = true;
    });
  }

  void _showDays() => _show(DateTimeCalendarView.days);

  void _stepHeader(int delta) {
    switch (_view) {
      case DateTimeCalendarView.days:
        _moveMonth(delta);
      case DateTimeCalendarView.months:
        _selectYear(_focusedDate.year + delta);
      case DateTimeCalendarView.years:
        _selectYear((_focusedDate.year + delta * 16).clamp(1, 9999));
    }
  }

  void _move(TraversalDirection direction) {
    final bigger = HeldCommands.biggerSteps.isHeld;
    switch (direction) {
      case TraversalDirection.left:
        bigger ? _moveMonth(-1) : _moveDays(-1);
      case TraversalDirection.right:
        bigger ? _moveMonth(1) : _moveDays(1);
      case TraversalDirection.up:
        bigger ? _moveMonth(-1) : _moveDays(-DateTime.daysPerWeek);
      case TraversalDirection.down:
        bigger ? _moveMonth(1) : _moveDays(DateTime.daysPerWeek);
    }
  }

  void _moveDays(int days) => _focus(_focusedDate.add(Duration(days: days)));

  void _goToDay(int day) =>
      _focus(DateTime.utc(_focusedDate.year, _focusedDate.month, day));

  void _pick(DateTime date) {
    if (widget.enabled && (widget.selectableDate?.call(date) ?? true)) {
      widget.onChanged(date);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DateTimeCalendarHeader(
          visibleMonth: _visibleMonth,
          view: _view,
          onPrevious: () => _stepHeader(-1),
          onNext: () => _stepHeader(1),
          onMonthPickerRequested: () => _show(DateTimeCalendarView.months),
          onYearPickerRequested: () => _show(DateTimeCalendarView.years),
        ),
        SizedBox(height: context.spacing.space2),
        switch (_view) {
          DateTimeCalendarView.days => _buildDays(context),
          DateTimeCalendarView.months => _buildMonths(),
          DateTimeCalendarView.years => _buildYears(),
        },
      ],
    );
  }

  Widget _buildMonths() => DateTimeCalendarSelectionGrid(
    label: "Choose month",
    items: [
      for (var index = 0; index < calendarMonthNames.length; index++)
        (value: index + 1, label: calendarMonthNames[index]),
    ],
    selectedValue: _visibleMonth.month,
    columns: 3,
    onSelected: (month) {
      _selectMonth(month);
      _showDays();
    },
    onLeave: _showDays,
  );

  Widget _buildYears() {
    final startYear = ((_visibleMonth.year - 1) ~/ 16) * 16 + 1;
    return DateTimeCalendarSelectionGrid(
      label: "Choose year",
      items: [
        for (var year = startYear; year < startYear + 16; year++)
          (value: year, label: "$year"),
      ],
      selectedValue: _visibleMonth.year,
      columns: 4,
      onSelected: (year) {
        _selectYear(year);
        _showDays();
      },
      onLeave: _showDays,
    );
  }

  Widget _buildDays(BuildContext context) {
    final first = DateTime.utc(_visibleMonth.year, _visibleMonth.month);
    final gridStart = first.subtract(Duration(days: first.weekday - 1));
    return Column(
      children: [
        Row(
          children: [
            for (final weekday in _weekdays)
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    weekday,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: context.colors.contentSecondary),
                  ),
                ),
              ),
          ],
        ),
        // Room for the ring around the days.
        SizedBox(height: context.spacing.space2),
        FocusBlock(
          autofocus: widget.autofocus,
          entersAtOnce: _returned,
          onMove: _move,
          onActivate: () => _pick(_focusedDate),
          shortcuts: [
            for (final (command, move) in [
              (FieldCommands.first, () => _goToDay(1)),
              (
                FieldCommands.last,
                () => _goToDay(
                  daysInMonth(_focusedDate.year, _focusedDate.month),
                ),
              ),
              (
                FieldCommands.bigStepUp,
                () => _moveMonth(HeldCommands.biggerSteps.isHeld ? -12 : -1),
              ),
              (
                FieldCommands.bigStepDown,
                () => _moveMonth(HeldCommands.biggerSteps.isHeld ? 12 : 1),
              ),
            ])
              ActionShortcut(
                command: command,
                priority: 0,
                show: false,
                onInvoke: (_) => move(),
              ),
          ],
          builder: (context, focus, enter) => Semantics(
            focusable: true,
            focused: focus != BlockFocus.away,
            label: "Calendar date",
            value: _focusedDate.semanticCalendarLabel,
            hint: widget.enabled
                ? "Press Enter to go through the days and again to select one"
                : "Press Enter to look through the days",
            child: SlidingWeeks(
              first: gridStart,
              week: (monday) => Row(
                children: [
                  for (var day = 0; day < DateTime.daysPerWeek; day++)
                    Expanded(
                      child: _day(
                        monday.add(Duration(days: day)),
                        focused: focus == BlockFocus.inside,
                        enter: enter,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _day(
    DateTime date, {
    required bool focused,
    required VoidCallback enter,
  }) {
    final selectable =
        widget.enabled && (widget.selectableDate?.call(date) ?? true);
    return CalendarCell(
      label: "${date.day}",
      semanticLabel: date.semanticCalendarLabel,
      selected: date.hasSameCalendarDate(widget.value),
      focused: focused && date.hasSameCalendarDate(_focusedDate),
      quiet: date.month != _visibleMonth.month,
      today: date.hasSameCalendarDate(DateTime.now()),
      onPressed: selectable
          ? () {
              enter();
              _focus(date);
              _pick(date);
            }
          : null,
    );
  }
}
