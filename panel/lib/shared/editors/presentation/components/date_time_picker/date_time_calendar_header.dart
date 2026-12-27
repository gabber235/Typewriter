import "package:typewriter_panel/typewriter_panel.dart";

/// The navigation level currently shown by [DateTimeCalendar].
enum DateTimeCalendarView { days, months, years }

/// Displays the active calendar period and changes its granularity.
///
/// The navigation callbacks move the period at the active granularity, while
/// the picker callbacks switch between day, month, and year views. The header
/// does not select a date or own the calendar value; [DateTimeCalendar]
/// coordinates those decisions.
class DateTimeCalendarHeader extends StatelessWidget {
  const DateTimeCalendarHeader({
    required this.visibleMonth,
    required this.view,
    required this.onPrevious,
    required this.onNext,
    required this.onMonthPickerRequested,
    required this.onYearPickerRequested,
    super.key,
  });

  final DateTime visibleMonth;
  final DateTimeCalendarView view;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onMonthPickerRequested;
  final VoidCallback onYearPickerRequested;

  String get _previousTooltip => switch (view) {
    DateTimeCalendarView.days => "Previous month",
    DateTimeCalendarView.months => "Previous year",
    DateTimeCalendarView.years => "Previous group of years",
  };

  String get _nextTooltip => switch (view) {
    DateTimeCalendarView.days => "Next month",
    DateTimeCalendarView.months => "Next year",
    DateTimeCalendarView.years => "Next group of years",
  };

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: "Calendar month and year",
    child: Row(
      children: [
        _StepButton(
          tooltip: _previousTooltip,
          command: FieldCommands.bigStepUp,
          icon: MaterialSymbols.chevron_left_rounded,
          onPressed: onPrevious,
        ),
        SizedBox(width: context.spacing.space1),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                // Wide enough for the longest name, so nothing beside it moves.
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: MediaQuery.textScalerOf(context).scale(126),
                  ),
                  child: _PickerButton(
                    key: const ValueKey("date_time_month_picker"),
                    label: calendarMonthNames[visibleMonth.month - 1],
                    selected: view == DateTimeCalendarView.months,
                    onPressed: onMonthPickerRequested,
                  ),
                ),
              ),
              SizedBox(width: context.spacing.space1),
              _PickerButton(
                key: const ValueKey("date_time_year_picker"),
                label: "${visibleMonth.year}",
                selected: view == DateTimeCalendarView.years,
                onPressed: onYearPickerRequested,
              ),
            ],
          ),
        ),
        SizedBox(width: context.spacing.space1),
        _StepButton(
          tooltip: _nextTooltip,
          command: FieldCommands.bigStepDown,
          icon: MaterialSymbols.chevron_right_rounded,
          onPressed: onNext,
        ),
      ],
    ),
  );
}

class _PickerButton extends StatelessWidget {
  const _PickerButton({
    required this.label,
    required this.selected,
    required this.onPressed,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Button(
    label: label,
    trailing: const Icones(MaterialSymbols.arrow_drop_down_rounded),
    strength: ButtonStrength.plain,
    selected: selected,
    onPressed: onPressed,
  );
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.command,
  });

  final Command? command;
  final String tooltip;
  final String icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Button.icon(
    label: tooltip,
    command: command,
    icon: Icones(icon),
    onPressed: onPressed,
  );
}
