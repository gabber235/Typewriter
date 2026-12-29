import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

final _noon = DateTime(2026, 12, 29, 12);

skir.ResourceId _entry(String name) => skir.ResourceId(value: "entry:$name");

RunStep _step(
  String name,
  int milliseconds, {
  RunStepState state = RunStepState.done,
}) => RunStep(
  entry: _entry(name),
  state: state,
  at: _noon.add(Duration(milliseconds: milliseconds)),
);

GraphTrail _trail(List<RunStep> steps) =>
    PageRun(player: "Steve", steps: steps).trail(const []);

void main() {
  double heatOf(GraphTrail trail, String name) =>
      trail.elements[GraphIdentifier(_entry(name).value)]!.heat;

  test("what ran later glows more, and a long wait does not press the steps "
      "before it together", () {
    final trail = _trail([
      _step("a", 0),
      _step("b", 100),
      _step("c", 200),
      _step("d", 60000),
    ]);

    expect(heatOf(trail, "d"), 1);
    expect(heatOf(trail, "c") - heatOf(trail, "b"), greaterThan(0.1));
    expect(heatOf(trail, "b") - heatOf(trail, "a"), greaterThan(0.1));
    expect(heatOf(trail, "a"), greaterThan(0));
  });

  test("steps of the same moment glow in their order", () {
    final trail = _trail([_step("a", 0), _step("b", 0), _step("c", 0)]);

    expect(heatOf(trail, "b"), greaterThan(heatOf(trail, "a")));
    expect(heatOf(trail, "c"), greaterThan(heatOf(trail, "b")));
  });

  test("what goes on is alive and what failed is broken", () {
    final trail = _trail([
      _step("a", 0, state: RunStepState.running),
      _step("b", 10, state: RunStepState.failed),
    ]);
    final [a, b] = trail.elements.values.toList();

    expect((a.alive, a.broken), (true, false));
    expect((b.alive, b.broken), (false, true));
  });

  group("a step says", () {
    final step = _step(
      "a",
      0,
    ).copyWith(until: _noon.add(const Duration(seconds: 4)));
    DateTime after(Duration passed) => step.until!.add(passed);

    test("how long ago it was over and how long it took", () {
      expect(step.saidShort(after(Duration.zero)), "Just now");
      expect(step.told(after(Duration.zero)), "Ran just now, took 4 s");
      expect(
        step.told(after(const Duration(seconds: 8))),
        "Ran 8 seconds ago, took 4 s",
      );
      expect(
        step.saidShort(after(const Duration(minutes: 3))),
        contains("3 minutes ago"),
      );
    });

    test("for how long it goes on", () {
      final running = step.copyWith(state: RunStepState.running, until: null);
      final now = _noon.add(const Duration(milliseconds: 3400));
      expect(running.saidShort(now), "Now, for 3 s");
      expect(running.told(now), "Runs now, for 3 s");
    });

    test("that it went wrong", () {
      final failed = step.copyWith(state: RunStepState.failed, until: _noon);
      final now = _noon.add(const Duration(seconds: 5));
      expect(failed.told(now), "Went wrong 5 seconds ago");
    });
  });

  test("how long something took fits in a few signs", () {
    expect(const Duration(milliseconds: 400).lasted, "0.4 s");
    expect(const Duration(seconds: 4).lasted, "4 s");
    expect(const Duration(seconds: 42).lasted, "42 s");
    expect(const Duration(minutes: 5).lasted, "5 min");
    expect(const Duration(hours: 2).lasted, "2 h");
  });
}
