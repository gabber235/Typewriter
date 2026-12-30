import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test("duration text reads every unit, sign and exact microsecond total", () {
    for (final entry in {
      "2w 5d 23h 59m 59s 999ms": 1727999999,
      "-1h 2min 3s": -3723000,
      "+1000us": 1,
      "0ms": 0,
      "1h30m": 5400000,
      "1.5h": 5400000,
      "1,5 hours": 5400000,
      "2 Hours and 5 minutes": 7500000,
      "1h, 2m": 3720000,
      "2 weeks": 1209600000,
      " 1s ": 1000,
      "-${PortableDurationMilliseconds.maximum}ms":
          -PortableDurationMilliseconds.maximum,
    }.entries) {
      expect(entry.key.durationMilliseconds, entry.value, reason: entry.key);
    }
  });

  test("duration text refuses other words, partial milliseconds, repeated "
      "units, a bare number and clock notation", () {
    for (final entry in {
      "soon": "Write it like 1d 12h, 90m or 1.5h",
      "1h soon": "Write it like 1d 12h, 90m or 1.5h",
      "30": "Add a unit, such as 30s, 30m or 30h",
      "1.5ms": "Duration must use whole milliseconds",
      "1us": "Duration must use whole milliseconds",
      "1m 2min": "Write the minutes once",
      "01:02:03": "Write it like 1d 12h, 90m or 1.5h",
      "${BigInt.from(PortableDurationMilliseconds.maximum) + BigInt.one}ms":
          "This is longer than a duration can be",
    }.entries) {
      expect(
        () => entry.key.durationMilliseconds,
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            "message",
            entry.value,
          ),
        ),
        reason: entry.key,
      );
    }
  });

  test("duration text written for a duration reads back as that duration", () {
    for (final milliseconds in [
      0,
      1,
      -3723000,
      1727999999,
      PortableDurationMilliseconds.maximum,
      -PortableDurationMilliseconds.maximum,
    ]) {
      expect(
        milliseconds.durationText.durationMilliseconds,
        milliseconds,
        reason: milliseconds.durationText,
      );
    }
    expect(3723000.durationText, "1h 2m 3s");
    expect(0.durationText, "0s");
    expect(30.days.inMilliseconds.durationText, "30d");
  });

  test("a step takes the unit people think in at that length", () {
    const format = DurationFormat(
      minimum: Duration(minutes: 5),
      maximum: Duration(days: 30),
    );
    for (final (from, less, more) in [
      (7.days, 6.days, 8.days),
      (1.days, 23.hours, 2.days),
      (1.hours, 59.minutes, 2.hours),
      (5.minutes, null, 6.minutes),
      (30.days, 29.days, null),
    ]) {
      expect(format.next(from, -1), less, reason: "less than $from");
      expect(format.next(from, 1), more, reason: "more than $from");
    }
  });
}
