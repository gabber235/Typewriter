import "package:typewriter_panel/typewriter_panel.dart";

/// The units people write a duration in, largest first, in microseconds.
const _units = {
  "w": 604800000000,
  "d": 86400000000,
  "h": 3600000000,
  "m": 60000000,
  "s": 1000000,
  "ms": 1000,
  "us": 1,
};

/// The most milliseconds a whole number holds exactly on the web too.
const _most = 9007199254740991;

/// Every way to write a unit.
const _words = {
  "w": "w",
  "wk": "w",
  "week": "w",
  "d": "d",
  "day": "d",
  "h": "h",
  "hr": "h",
  "hour": "h",
  "m": "m",
  "min": "m",
  "minute": "m",
  "s": "s",
  "sec": "s",
  "second": "s",
  "ms": "ms",
  "msec": "ms",
  "millisecond": "ms",
  "us": "us",
  "microsecond": "us",
};

/// One amount with its unit, such as "1.5 hours".
final _part = RegExp(r"(\d+)(?:[.,](\d+))?\s*([a-z]+)", caseSensitive: false);

/// What may stand between two parts.
final _between = RegExp(r"^(\s|,|and\b)*$", caseSensitive: false);

/// The text a duration field shows for a duration in milliseconds.
extension DurationText on int {
  /// The largest units first, such as `1h 2m 3s`, with `0s` for zero and a
  /// leading `-` for negative durations. Weeks are read but not written, since
  /// "30d" says more than "4w 2d".
  String get durationText {
    var remainder = BigInt.from(this).abs();
    final parts = <String>[];
    for (final MapEntry(key: unit, value: microseconds) in _units.entries) {
      if (unit == "w" || unit == "us") continue;
      final divisor = BigInt.from(microseconds ~/ 1000);
      final count = remainder ~/ divisor;
      remainder %= divisor;
      if (count != BigInt.zero) parts.add("$count$unit");
    }
    return "${this < 0 ? "-" : ""}${parts.isEmpty ? "0s" : parts.join(" ")}";
  }
}

/// Reading the text a person types for a duration.
extension DurationTextParsing on String {
  /// The milliseconds of a duration such as `2w 5d 23h 59m`, `1h30m`, `1.5h`
  /// or `2 hours and 5 minutes`, with an optional sign. Each unit appears at
  /// most once, and the whole must come out in whole milliseconds.
  ///
  /// Throws a [FormatException] for any other text and for more milliseconds
  /// than every platform counts exactly.
  int get durationMilliseconds {
    var input = trim();
    final negative = input.startsWith("-");
    if (negative || input.startsWith("+")) input = input.substring(1).trim();
    if (RegExp(r"^\d+$").hasMatch(input)) {
      throw FormatException(
        "Add a unit, such as ${input}s, ${input}m or ${input}h",
      );
    }
    const wrong = FormatException("Write it like 1d 12h, 90m or 1.5h");
    final seen = <String>{};
    var total = BigInt.zero;
    var end = 0;
    for (final part in _part.allMatches(input)) {
      if (!_between.hasMatch(input.substring(end, part.start))) throw wrong;
      end = part.end;
      final word = part[3]!.toLowerCase();
      final unit =
          _words[word] ??
          (word.length > 2 && word.endsWith("s")
              ? _words[word.substring(0, word.length - 1)]
              : null);
      if (unit == null) throw wrong;
      if (!seen.add(unit)) {
        throw FormatException("Write the ${_named[unit]} once");
      }
      final fraction = part[2] ?? "";
      final scale = BigInt.from(10).pow(fraction.length);
      final amount =
          BigInt.parse("${part[1]}$fraction") * BigInt.from(_units[unit]!);
      if (amount.remainder(scale) != BigInt.zero) throw _partial;
      total += amount ~/ scale;
    }
    if (seen.isEmpty || !_between.hasMatch(input.substring(end))) throw wrong;
    if (total.remainder(BigInt.from(1000)) != BigInt.zero) throw _partial;
    var milliseconds = total ~/ BigInt.from(1000);
    if (negative) milliseconds = -milliseconds;
    final maximum = BigInt.from(_most);
    if (milliseconds < -maximum || milliseconds > maximum) {
      throw const FormatException("This is longer than a duration can be");
    }
    return milliseconds.toInt();
  }
}

const _partial = FormatException("Duration must use whole milliseconds");

const _named = {
  "w": "weeks",
  "d": "days",
  "h": "hours",
  "m": "minutes",
  "s": "seconds",
  "ms": "milliseconds",
  "us": "microseconds",
};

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
