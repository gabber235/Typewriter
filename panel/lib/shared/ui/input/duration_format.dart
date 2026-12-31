import "package:typewriter_panel/typewriter_panel.dart";

/// Writes a duration as `1d 12h`, and reads every usual way to write one.
///
/// The arrows up and down change the part at the cursor.
class DurationFormat extends FieldFormat<Duration> {
  const DurationFormat({this.minimum, this.maximum});

  final Duration? minimum;
  final Duration? maximum;

  @override
  String get name => "duration";

  @override
  String get hint => "Such as 1d 12h or 90m";

  @override
  bool get steps => true;

  @override
  String write(Duration value) => value.inMilliseconds.durationText;

  @override
  Duration read(String text) =>
      Duration(milliseconds: text.durationMilliseconds);

  @override
  String? check(Duration value) {
    if (minimum case final minimum? when value < minimum) {
      return "Use at least ${explain(minimum)}";
    }
    if (maximum case final maximum? when value > maximum) {
      return "Use at most ${explain(maximum)}";
    }
    return null;
  }

  @override
  String explain(Duration value) {
    final words = prettyDuration(
      value.abs(),
      tersity: DurationTersity.millisecond,
      upperTersity: DurationTersity.day,
      conjunction: " and ",
    );
    return value.isNegative ? "minus $words" : words;
  }

  /// [value] a natural step shorter or longer: by days, below a day by hours
  /// and below an hour by minutes. Null when that is not allowed.
  Duration? next(Duration value, int by) {
    // One day less is hours, and not nothing.
    bool counts(Duration unit) => by < 0 ? value > unit : value >= unit;
    const day = Duration(days: 1);
    const hour = Duration(hours: 1);
    final unit = counts(day)
        ? day
        : counts(hour)
        ? hour
        : const Duration(minutes: 1);
    final next = value + unit * by;
    return next.isNegative || check(next) != null ? null : next;
  }

  @override
  TextEditingValue? step(TextEditingValue text, int by) {
    final parts = _part.allMatches(text.text).toList();
    final cursor = text.selection.extentOffset;
    final part =
        parts.firstWhereOrNull((part) => cursor <= part.end) ??
        parts.lastOrNull;
    if (part == null) return null;
    final amount = BigInt.parse(part[1]!) + BigInt.from(by);
    if (amount.isNegative) return null;
    final end = part.start + part[1]!.length;
    final next = text.text.replaceRange(part.start, end, "$amount");
    final moved = next.length - text.text.length;
    return TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset:
            (cursor < 0 ? text.text.length : cursor) +
            (cursor >= 0 && cursor < end ? 0 : moved),
      ),
    );
  }
}
