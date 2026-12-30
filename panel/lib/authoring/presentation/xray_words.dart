import "package:typewriter_panel/typewriter_panel.dart";

/// How long ago something was, in words that change seldom: by five seconds in
/// the first minute, and by whole minutes, hours and days after that.
extension CalmAge on Duration {
  static const _first = Duration(seconds: 5);

  /// Such as "just now", "10 s ago" or "3 min ago".
  String get ago => this < _first ? "just now" : "$_calm ago";

  /// Such as "for 3 min", or nothing while it only began.
  String get soFar => this < _first ? "" : "for $_calm";

  String get _calm => inSeconds < 60 ? "${inSeconds ~/ 5 * 5} s" : lasted;

  /// How long it stays true.
  Duration get untilNext {
    final step = inSeconds < 60
        ? _first
        : inMinutes < 60
        ? const Duration(minutes: 1)
        : const Duration(hours: 1);
    final passed = max(0, inMicroseconds) % step.inMicroseconds;
    return step - Duration(microseconds: passed);
  }
}

extension LastedWords on Duration {
  /// How long something took, such as 0.4 s or 3 min.
  String get lasted => switch (inMilliseconds) {
    < 0 => "0 s",
    < 9950 => "${(inMilliseconds / 1000).toStringAsFixed(1)} s".replaceFirst(
      ".0 ",
      " ",
    ),
    < 60000 => "$inSeconds s",
    < 3600000 => "$inMinutes min",
    < 172800000 => "$inHours h",
    _ => "$inDays days",
  };
}

extension ClockWords on Duration {
  /// As on a clock that runs from 0:00, such as 5:06 or 1:02:30.
  String get onClock {
    String two(int part) => "${part % 60}".padLeft(2, "0");
    return inHours > 0
        ? "$inHours:${two(inMinutes)}:${two(inSeconds)}"
        : "$inMinutes:${two(inSeconds)}";
  }
}

extension LaterWords on Duration {
  /// How long after [what] something came, such as "0.4 s after Welcome".
  String after(String what) =>
      inMilliseconds < 50 ? "Right after $what" : "$lasted after $what";

  /// How long after a run began something came, such as "After 6 s".
  String get sinceStart =>
      inMilliseconds < 50 ? "At the start" : "After $lasted";
}

extension XRayStateWords on XRayState {
  /// In as few words as there is room for under a card.
  String said(DateTime now) {
    final left = ends?.difference(now);
    if (left != null && left > Duration.zero) {
      return "Now, ${left.lasted} to go";
    }
    final soFar = since == null ? "" : now.difference(since!).soFar;
    return soFar.isEmpty ? "Now" : "Now, $soFar";
  }
}

extension XRayVisitWords on XRayVisit {
  String said(DateTime now) {
    if (into case final into?) {
      // Without its beginning nobody knows how long the run took to get here,
      // only where this is on the ruler.
      final when = path.path.cut ? "At ${into.onClock}" : into.sinceStart;
      return moment.failed ? "Went wrong ${when.toLowerCase()}" : when;
    }
    final ago = now.difference(moment.last).ago;
    final runs = path.times;
    if (moment.failed) return "Went wrong $ago";
    if (runs > 2) {
      return ago == "just now"
          ? "$runs times$_often"
          : "$runs times, last $ago";
    }
    if (times > 1) return "$times times, last $ago";
    return ago == "just now" ? "Just now" : ago;
  }

  /// How often the path runs, such as ", about 3 a second".
  String get _often => switch (path.perSecond) {
    <= 0 => "",
    < 0.75 => ", about 1 every 2 s",
    final often => ", about ${often.round()} a second",
  };

  /// All of it, for who asks.
  String told(DateTime now) {
    final took = switch (moment.until?.difference(moment.at)) {
      final took? when took >= const Duration(milliseconds: 50) =>
        ", took ${took.lasted}",
      _ => "",
    };
    final ago = now.difference(moment.last).ago;
    if (path.times > 2 && !moment.failed) {
      return "Happened ${path.times} times$_often, last $ago$took";
    }
    return "${moment.failed ? "Went wrong" : "Happened"} $ago$took";
  }
}

/// Words that depend on what time it is, and stay true as it passes. They are
/// written again only when they change.
class Aging extends HookWidget {
  const Aging(this.words, {required this.since, this.style, super.key});

  final String Function(DateTime now) words;

  /// What it counts from. All that count from it change together.
  final DateTime? since;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final now = clock.now();
    useRefreshAt(switch (since) {
      final since? => now.add(now.difference(since).untilNext),
      null => now,
    }, now: clock.now);
    return Text(
      words(now),
      textWidthBasis: TextWidthBasis.longestLine,
      style: style,
    );
  }
}
