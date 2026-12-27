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

  /// The first and last dates that have a year of four digits.
  static final _earliest = DateTime.utc(1);
  static final _latest = DateTime.utc(9999, 12, 31);

  late DateTime _focusedDate;
  late DateTime _visibleMonth;
  DateTimeCalendarView _view = DateTimeCalendarView.days;

  /// The month a person is at while they choose a month or a year, which is no
  /// choice yet.
  DateTime? _looking;

  /// The day a person typed so far.
  var _typed = "";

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

  void _focus(DateTime date) {
    final next = date.isBefore(_earliest)
        ? _earliest
        : date.isAfter(_latest)
        ? _latest
        : date;
    setState(() {
      _focusedDate = next;
      _visibleMonth = DateTime.utc(next.year, next.month);
    });
  }

  void _moveMonth(int delta) => _focus(_focusedDate.moveMonth(delta));

  /// Goes to the same day in [month], as far as it has that day.
  void _goToMonth(DateTime month) => _focus(
    DateTime.utc(
      month.year,
      month.month,
      _focusedDate.day.clamp(1, daysInMonth(month.year, month.month)),
    ),
  );

  void _lookAt(int year, int month) =>
      setState(() => _looking = DateTime.utc(year.clamp(1, 9999), month));

  void _show(DateTimeCalendarView view) {
    setState(() {
      _view = _view == view ? DateTimeCalendarView.days : view;
      _returned = true;
      _looking = _view == DateTimeCalendarView.days ? null : _visibleMonth;
    });
  }

  void _showDays() => _show(DateTimeCalendarView.days);

  void _stepHeader(int delta) {
    final at = _looking ?? _visibleMonth;
    switch (_view) {
      case DateTimeCalendarView.days:
        _moveMonth(delta);
      case DateTimeCalendarView.months:
        _lookAt(at.year + delta, at.month);
      case DateTimeCalendarView.years:
        _lookAt(at.year + delta * 16, at.month);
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
        bigger ? _moveMonth(-1) : _moveDays(-_week);
      case TraversalDirection.down:
        bigger ? _moveMonth(1) : _moveDays(_week);
    }
  }

  void _moveDays(int days) => _focus(_focusedDate.add(Duration(days: days)));

  void _goToDay(int day) =>
      _focus(DateTime.utc(_focusedDate.year, _focusedDate.month, day));

  bool _typeDay(String typed) {
    final day = int.tryParse(typed);
    final days = daysInMonth(_focusedDate.year, _focusedDate.month);
    if (typed.isNotEmpty && (day == null || day < 1 || day > days)) {
      return false;
    }
    setState(() => _typed = typed);
    if (day != null) _goToDay(day);
    return true;
  }

  /// The month of the year in view with that name or number. Several begin with
  /// the same letters, so the first of them.
  int? _findMonth(String typed) {
    final number = int.tryParse(typed);
    final month = number == null
        ? calendarMonthNames.indexWhere(
            (name) => name.toLowerCase().startsWith(typed),
          )
        : number - 1;
    if (month < 0 || month >= _months) return null;
    return _numberOf(DateTime.utc((_looking ?? _visibleMonth).year, month + 1));
  }

  /// The year nearest to the one in view that begins with those digits.
  int? _findYear(String typed) {
    final digits = int.tryParse(typed);
    if (digits == null || digits == 0 || typed.length > 4) return null;
    final open = pow(10, 4 - typed.length).toInt();
    final year = (_looking ?? _visibleMonth).year;
    return year.clamp(digits * open, digits * open + open - 1) - 1;
  }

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
          visibleMonth: _looking ?? _visibleMonth,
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

  static const _week = DateTime.daysPerWeek;
  static const _months = DateTime.monthsPerYear;

  /// Months are numbered through from January of year zero.
  static int _numberOf(DateTime month) =>
      month.year * _months + month.month - 1;
  static DateTime _monthOf(int number) =>
      DateTime.utc(number ~/ _months, number % _months + 1);

  Widget _buildMonths() => DateTimeCalendarSelectionGrid(
    label: "Choose month",
    nameOf: (number) => calendarMonthNames[number % _months],
    find: _findMonth,
    selected: _numberOf(_visibleMonth),
    looking: _numberOf(_looking ?? _visibleMonth),
    lowest: _numberOf(_earliest),
    highest: _numberOf(_latest),
    columns: 3,
    byPage: true,
    onLook: (number) {
      final month = _monthOf(number);
      _lookAt(month.year, month.month);
    },
    onSelected: (number) {
      _goToMonth(_monthOf(number));
      _showDays();
    },
    onLeave: _showDays,
  );

  Widget _buildYears() => DateTimeCalendarSelectionGrid(
    label: "Choose year",
    nameOf: (number) => "${number + 1}",
    find: _findYear,
    selected: _visibleMonth.year - 1,
    looking: (_looking ?? _visibleMonth).year - 1,
    highest: _latest.year - 1,
    columns: 4,
    onLook: (number) => _lookAt(number + 1, _visibleMonth.month),
    onSelected: (number) {
      _goToMonth(DateTime.utc(number + 1, _visibleMonth.month));
      _showDays();
    },
    onLeave: _showDays,
  );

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
          onTyped: _typeDay,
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
                ? "Type a day, or press Enter to go through them and again to "
                      "select one"
                : "Press Enter to look through the days",
            child: SlidingRows(
              // The very first day was a Monday, so weeks count from there.
              first: gridStart.difference(_earliest).inDays ~/ _week,
              shown: 6,
              height: CalendarCell.height,
              scrollStep: 120,
              onScrolled: _moveMonth,
              row: (week) => Row(
                children: [
                  for (var day = 0; day < _week; day++)
                    Expanded(
                      child: _day(
                        _earliest.add(Duration(days: week * _week + day)),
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
    final here = date.month == _visibleMonth.month;
    final day = "${date.day}";
    return CalendarCell(
      label: day,
      typed: _typed.isEmpty
          ? null
          : here && day.startsWith(_typed)
          ? _typed.length
          : 0,
      semanticLabel: date.semanticCalendarLabel,
      selected: date.hasSameCalendarDate(widget.value),
      focused: focused && date.hasSameCalendarDate(_focusedDate),
      quiet: !here,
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
