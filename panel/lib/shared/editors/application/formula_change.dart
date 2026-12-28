import "package:typewriter_panel/typewriter_panel.dart";

/// The one stretch of a text that differs after it was edited.
final class FormulaChange {
  const FormulaChange._(this.start, this.oldEnd, this.newEnd);

  factory FormulaChange.between(String before, String after) {
    final shortest = min(before.length, after.length);
    var start = 0;
    while (start < shortest && before[start] == after[start]) {
      start++;
    }
    var same = 0;
    while (same < shortest - start &&
        before[before.length - 1 - same] == after[after.length - 1 - same]) {
      same++;
    }
    return FormulaChange._(start, before.length - same, after.length - same);
  }

  final int start;
  final int oldEnd;
  final int newEnd;

  /// Where [range] is after the edit, or null when the edit touched it.
  TextRange? around(TextRange range) {
    if (range.end < start || range.end == start && oldEnd > start) return range;
    if (range.start < oldEnd || range.start == start) return null;
    return _shifted(range.start, range.end);
  }

  /// Where [range] is after the edit, stretched by what was written in it. Null
  /// when the edit reached past its edges.
  TextRange? within(TextRange range) {
    if (range.end < start) return range;
    if (start >= range.start && oldEnd <= range.end) {
      return TextRange(start: range.start, end: range.end + newEnd - oldEnd);
    }
    return range.start >= oldEnd ? _shifted(range.start, range.end) : null;
  }

  TextRange _shifted(int from, int to) =>
      TextRange(start: from + newEnd - oldEnd, end: to + newEnd - oldEnd);
}
