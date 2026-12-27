import "package:typewriter_panel/typewriter_panel.dart";

/// Groups calendar and clock controls for [DateTimePickerField].
///
/// The field remains the value owner. Calendar and time controls emit complete
/// [DateTime] values through [onChanged], preserving the unedited component so
/// callers can treat date only and time only inputs as one binding. The surface
/// does not commit or cancel an interaction; its parent decides that lifecycle.
class DateTimePickerSurface extends StatelessWidget {
  const DateTimePickerSurface({
    required this.value,
    required this.parts,
    required this.enabled,
    required this.onChanged,
    this.replacing = false,
    this.limits = const DateTimeLimits(),
    this.popup = const PickerPopup(),
    super.key,
  });

  final DateTime value;
  final DateTimeParts parts;
  final bool enabled;
  final ValueChanged<DateTime> onChanged;
  final bool replacing;
  final DateTimeLimits limits;
  final PickerPopup popup;

  @override
  Widget build(BuildContext context) {
    return MenuSurface(
      color: popup.color,
      shape: popup.shape,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: "Date and time picker",
          child: Padding(
            padding: popup.padding ?? EdgeInsets.all(context.spacing.space3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (replacing)
                  Padding(
                    padding: EdgeInsets.all(context.spacing.space2),
                    child: const Text("Choose one replacement value."),
                  ),
                if (parts.hasDate)
                  DateTimeCalendar(
                    value: value,
                    selectableDate: (date) {
                      final candidate = value.withDate(date);
                      return limits.allow(candidate);
                    },
                    enabled: enabled,
                    autofocus: true,
                    onChanged: (date) => onChanged(value.withDate(date)),
                  ),
                if (parts.hasDate && parts.hasTime)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: context.spacing.space2,
                    ),
                    child: const MenuDivider(),
                  ),
                if (parts.hasTime)
                  DateTimeFields(
                    value: value,
                    enabled: enabled,
                    autofocus: !parts.hasDate,
                    onChanged: (candidate) {
                      if (limits.allow(candidate)) {
                        onChanged(candidate);
                      }
                    },
                  ),
                if (parts.hasTime && limits.step != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final direction in [-1, 1])
                        Button.icon(
                          label: direction < 0
                              ? "Decrease time"
                              : "Increase time",
                          icon: Icon(direction < 0 ? Icons.remove : Icons.add),
                          onPressed: enabled
                              ? () {
                                  final milliseconds =
                                      BigInt.from(
                                        value.millisecondsSinceEpoch,
                                      ) +
                                      BigInt.from(limits.step!.inMilliseconds) *
                                          BigInt.from(direction);
                                  final limit = BigInt.from(8640000000000000);
                                  if (milliseconds < -limit ||
                                      milliseconds > limit) {
                                    return;
                                  }
                                  final candidate =
                                      DateTime.fromMillisecondsSinceEpoch(
                                        milliseconds.toInt(),
                                        isUtc: value.isUtc,
                                      );
                                  if (limits.allow(candidate)) {
                                    onChanged(candidate);
                                  }
                                }
                              : null,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Which parts of a moment a person chooses.
enum DateTimeParts {
  date(label: "date", hasDate: true, hasTime: false),
  time(label: "time", hasDate: false, hasTime: true),
  both(label: "date and time", hasDate: true, hasTime: true);

  const DateTimeParts({
    required this.label,
    required this.hasDate,
    required this.hasTime,
  });

  final String label;
  final bool hasDate;
  final bool hasTime;
}

/// Between which moments a person chooses, and in steps of how long.
@immutable
final class DateTimeLimits {
  const DateTimeLimits({this.earliest, this.latest, this.step});

  final DateTime? earliest;
  final DateTime? latest;

  /// How far one press moves the time, or null without buttons for that.
  final Duration? step;

  bool allow(DateTime moment) =>
      !(earliest?.isAfter(moment) ?? false) &&
      !(latest?.isBefore(moment) ?? false);
}
