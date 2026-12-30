import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

final _noon = DateTime(2026, 12, 29, 12);
final _bell = skir.ResourceId(value: "entry:bell");

XRayVisit _visit({
  bool failed = false,
  int runs = 1,
  int times = 1,
  double over = 3.9,
}) {
  final moment = XRayMoment(
    id: "1",
    entry: _bell,
    at: _noon.subtract(const Duration(seconds: 4)),
    until: _noon,
    failed: failed,
  );
  return XRayVisit(
    path: RememberedPath(
      times: runs,
      began: moment.at.subtract(Duration(milliseconds: (over * 1000).round())),
      path: XRayPath(
        trigger: XRayTrigger(entry: _bell, event: "rings"),
        run: "1",
        moments: [moment],
      ),
    ),
    rank: 0,
    moment: moment,
    times: times,
    causes: const [],
    first: true,
  );
}

void main() {
  test("an age changes seldom", () {
    String after(int seconds) => Duration(seconds: seconds).ago;

    expect(after(0), "just now");
    expect(after(12), "10 s ago");
    expect(after(59), "55 s ago");
    expect(after(200), "3 min ago");
    expect(after(7300), "2 h ago");
    expect(after(260000), "3 days ago");
  });

  test("an age says when it changes next", () {
    Duration next(int seconds) => Duration(seconds: seconds).untilNext;

    expect(next(12), const Duration(seconds: 3));
    expect(next(200), const Duration(seconds: 40));
    expect(next(3600), const Duration(hours: 1));
  });

  test("what came at once tells no time", () {
    expect(Duration.zero.after("Welcome"), "Right after Welcome");
    expect(
      const Duration(milliseconds: 400).after("Welcome"),
      "0.4 s after Welcome",
    );
  });

  DateTime after(int seconds) => _noon.add(Duration(seconds: seconds));

  test("what is so now tells for how long, or how long it still takes", () {
    final wait = XRayState(entry: _bell, holds: true, since: _noon);

    expect(wait.said(after(2)), "Now");
    expect(wait.said(after(200)), "Now, for 3 min");
    expect(
      wait.copyWith(ends: after(3600)).said(after(720)),
      "Now, 48 min to go",
    );
  });

  test("what happened tells its age from when it was over", () {
    expect(_visit().said(after(1)), "Just now");
    expect(_visit().said(after(200)), "3 min ago");
    expect(_visit().told(after(200)), "Happened 3 min ago, took 4 s");
    expect(_visit(failed: true).said(after(200)), "Went wrong 3 min ago");
    expect(_visit(times: 3).said(after(200)), "3 times, last 3 min ago");
  });

  test("a replay counts from the start only while it has the start", () {
    String said(Duration into, {bool cut = false, bool failed = false}) {
      final visit = _visit(failed: failed);
      return visit
          .copyWith(
            into: into,
            path: visit.path.copyWith.path(cut: cut),
          )
          .said(_noon);
    }

    const later = Duration(seconds: 4);
    expect(said(Duration.zero), "At the start");
    expect(said(later), "After 4 s");
    expect(said(later, failed: true), "Went wrong after 4 s");

    expect(said(Duration.zero, cut: true), "At 0:00");
    expect(said(later, cut: true), "At 0:04");
    expect(said(later, cut: true, failed: true), "Went wrong at 0:04");
  });

  test("what keeps happening is one thing", () {
    expect(_visit(runs: 40).said(after(1)), "40 times, about 10 a second");
    expect(
      _visit(runs: 3, over: 4).said(after(1)),
      "3 times, about 1 every 2 s",
    );
    expect(_visit(runs: 40).said(after(200)), "40 times, last 3 min ago");
  });

  test("a ruler counts on a clock from the first event", () {
    expect(Duration.zero.onClock, "0:00");
    expect(const Duration(seconds: 306).onClock, "5:06");
    expect(const Duration(seconds: 3750).onClock, "1:02:30");
  });

  test("how long something took fits in a few signs", () {
    expect(const Duration(milliseconds: 400).lasted, "0.4 s");
    expect(const Duration(seconds: 42).lasted, "42 s");
    expect(const Duration(minutes: 5).lasted, "5 min");
    expect(const Duration(hours: 2).lasted, "2 h");
  });
}
