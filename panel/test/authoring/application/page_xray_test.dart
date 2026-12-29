import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

final _noon = DateTime(2026, 12, 29, 12);

skir.ResourceId _id(String name) => skir.ResourceId(value: name);
GraphIdentifier _card(String name) => GraphIdentifier(name);

/// A run from "a>b>c": each led to the next one, a second later.
XRayPath _run(String way, {int minute = 0, Set<String> failed = const {}}) {
  final names = way.split(">");
  return XRayPath(
    trigger: XRayTrigger(entry: _id(names.first), event: "runs"),
    run: "$way at $minute",
    moments: [
      for (final (index, name) in names.indexed)
        XRayMoment(
          id: "$index",
          entry: _id(name),
          at: _noon.add(Duration(minutes: minute, seconds: index)),
          causes: {if (index > 0) "${index - 1}"},
          failed: failed.contains(name),
        ),
    ],
  );
}

/// The page holds whatever does not begin with "far".
PageXRay _page(List<XRayPath> paths, {List<XRayState> states = const []}) =>
    PageXRay.of(
      PlayerXRay(states: states),
      const XRayMemory().heard(paths),
      player: "Steve",
      page: _id("page"),
      owns: (entry) => !entry.value.startsWith("far"),
    );

PortableResourceEdge _line(String from, String to) => PortableResourceEdge(
  source: _id(from),
  target: _id(to),
  link: skir.ValueLocation(
    resource: _id(from),
    path: editorRootPath.field("triggers").field(to),
  ),
  outlet: "triggers",
);

void main() {
  test("what is so now is lit steadily, and what is not stays dark", () {
    final page = _page(
      const [],
      states: [
        XRayState(entry: _id("harbour"), holds: true),
        XRayState(entry: _id("regulars"), holds: false, told: "visits is 4"),
      ],
    );
    final glows = page.trail(const []).elements;

    expect(glows[_card("harbour")], const GraphGlow(steady: 1));
    expect(glows, isNot(contains(_card("regulars"))));
    expect(page.states[_id("regulars")]!.told, "visits is 4");
  });

  test("of two paths through one card and line the newest is told first", () {
    final page = _page([_run("a>c>d", minute: 1), _run("b>c>d", minute: 5)]);

    final [now, before] = page.visitsOf(_id("c"));
    expect(now.path.trigger.entry, _id("b"));
    expect(before.path.trigger.entry, _id("a"));
    final trail = page.trail([
      _line("a", "c"),
      _line("b", "c"),
      _line("c", "d"),
    ]);
    expect(trail.lines[_line("c", "d").id], trail.lines[_line("b", "c").id]);
    expect(
      trail.lines[_line("a", "c").id],
      lessThan(trail.lines[_line("b", "c").id]!),
    );
    expect(
      trail.elements[_card("a")]!.fresh,
      lessThan(trail.elements[_card("c")]!.fresh),
    );
  });

  test("a loop counts how many times it came by, and lights the way back", () {
    final page = _page([_run("a>b>a>b")]);

    expect(page.visitsOf(_id("b")).single.times, 2);
    final trail = page.trail([_line("a", "b"), _line("b", "a")]);
    expect(trail.lines.keys, {_line("a", "b").id, _line("b", "a").id});
    expect(trail.ways.single.steps, hasLength(4));
  });

  test("a path that failed is broken where it did, until a newer one goes "
      "well", () {
    final failed = _run("a>b", failed: {"b"});
    GraphGlow glowOf(PageXRay page) =>
        page.trail(const []).elements[_card("b")]!;

    expect(glowOf(_page([failed])).broken, isTrue);
    expect(glowOf(_page([failed, _run("c>b", minute: 1)])).broken, isFalse);
  });

  test("a step on another page is a door there and back", () {
    final page = _page([_run("far1>a>far2>b")]);

    final [a] = page.visitsOf(_id("a"));
    final [b] = page.visitsOf(_id("b"));
    expect(a.before, [_id("far1")]);
    expect(a.after, [_id("far2")]);
    expect(b.before, [_id("far2")]);
    expect(b.after, isEmpty);
    expect(a.first, isTrue);
    expect(b.first, isFalse);
    final glow = page.trail(const []).elements[_card("a")]!;
    expect((glow.comesIn, glow.goesOn), (true, true));
  });

  test("a path that never came by the page is not on it", () {
    expect(_page([_run("far1>far2")]).paths, isEmpty);
  });

  test("a trigger that keeps running looks the same each time", () {
    GraphTrail after(int runs) => _page([
      for (var run = 0; run < runs; run++)
        XRayPath(
          trigger: XRayTrigger(entry: _id("tick"), event: "runs"),
          run: "$run",
          moments: [
            XRayMoment(
              id: "moment $run",
              entry: _id("tick"),
              at: _noon.add(Duration(milliseconds: run * 100)),
            ),
          ],
        ),
    ]).trail(const []);

    expect(after(20), after(10));
  });

  test(
    "a formula knows what it gave last, and one that never ran nothing",
    () async {
      final run = _run("a>b");
      final page = _page([
        run.copyWith(
          moments: [
            run.moments.first.copyWith(gave: const {"player.name": "Steve"}),
          ],
        ),
      ]);
      const source = r'"Hi ${player.name}"';

      final gave = page.valuesOf(_id("a"))!;
      expect(await gave(source, const TextRange(start: 6, end: 17)), "Steve");
      expect(await gave(source, const TextRange(start: 6, end: 12)), isNull);
      expect(page.valuesOf(_id("b")), isNull);
    },
  );
}
