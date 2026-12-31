import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

final _noon = DateTime(2026, 12, 29, 12);

skir.ResourceId _id(String name) => skir.ResourceId(value: name);
GraphIdentifier _card(String name) => GraphIdentifier(name);

/// The bell led to a talk of six seconds, that to a wait of five minutes, and
/// that to stepping aboard and to a reward on another page.
final _path = RememberedPath(
  path: XRayPath(
    trigger: XRayTrigger(entry: _id("bell"), event: "ring"),
    run: "1",
    moments: [
      _moment("bell", 0),
      _moment("talk", 0, after: "bell", until: 6),
      _moment("wait", 6, after: "talk", until: 306),
      _moment("aboard", 306, after: "wait"),
      _moment("far reward", 306, after: "aboard"),
    ],
  ),
);

XRayMoment _moment(String name, int second, {String? after, int? until}) =>
    XRayMoment(
      id: name,
      entry: _id(name),
      at: _noon.add(Duration(seconds: second)),
      until: until == null ? null : _noon.add(Duration(seconds: until)),
      causes: {?after},
    );

skir.ResourceId _pageOf(skir.ResourceId entry) =>
    _id(entry.value.startsWith("far") ? "other page" : "page");

XRayReplay _at(int reached) =>
    XRayReplay.of(_path, pageOf: _pageOf).copyWith(reached: reached);

PageXRay _page(XRayReplay replay, {String page = "page"}) => replay.on(
  _id(page),
  player: "Steve",
  owns: (entry) => _pageOf(entry) == _id(page),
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
  test("a page shows what happened up to the moment, and nothing after it", () {
    final glows = _page(_at(2)).trail(const []).elements;

    expect(glows.keys, {_card("bell"), _card("talk"), _card("wait")});
    expect(glows[_card("wait")]!.fresh, 1);
    expect(
      glows[_card("bell")]!.fresh,
      lessThan(glows[_card("talk")]!.fresh),
      reason: "an outline fades with its age",
    );
  });

  test("what lasted is lit from when it began until it was over", () {
    bool holds(int reached, String entry) =>
        _page(_at(reached)).states[_id(entry)]?.holds ?? false;

    expect(holds(0, "talk"), isFalse);
    expect(holds(1, "talk"), isTrue);
    expect(holds(2, "talk"), isFalse);
    expect(holds(2, "wait"), isTrue);
    expect(holds(3, "wait"), isFalse);
    expect(holds(3, "aboard"), isFalse, reason: "that took no time");
  });

  test(
    "a page the run has not come to yet stays a film with nothing on it",
    () {
      final early = _page(_at(1), page: "other page").trail(const []);
      expect(early.elements, isEmpty);
      expect(early.isEmpty, isFalse);

      final there = _page(_at(4), page: "other page").trail(const []);
      expect(there.elements.keys, {_card("far reward")});
      expect(there.here, _card("far reward"));
      expect(there.elements[_card("far reward")]!.comesIn, isTrue);
    },
  );

  test("the light on a line goes with the moment, on and back", () {
    final replay = _at(0);
    final light = _page(replay).trail([_line("bell", "talk")]).light!;

    replay.position.dragBy(0.4);
    final [(line, halfway)] = light.travels.toList();
    expect(line, _line("bell", "talk").id);
    expect(halfway, closeTo(0.5, 0.01));

    replay.position.dragBy(-0.2);
    expect(light.travels.single.$2, closeTo(0.25, 0.01));
    replay.position.dragBy(-1);
    expect(light.travels, isEmpty);
    expect(replay.position.value, 0);
  });

  test("a line on another page has no light here", () {
    final replay = _at(3);
    final light = _page(
      replay,
      page: "other page",
    ).trail([_line("bell", "talk")]).light!;
    replay.position.dragBy(3.5);
    expect(light.travels, isEmpty);
  });

  testWidgets("a step goes to the next event, and two quick ones two further", (
    tester,
  ) async {
    final position = ReplayPosition(5);
    addTearDown(position.end);

    position.stepBy(1);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    expect(position.value, inExclusiveRange(0, 1));
    position.stepBy(1);
    await tester.pumpAndSettle();
    expect(position.value, 2);

    position.stepBy(-1);
    await tester.pumpAndSettle();
    expect(position.value, 1);
    position
      ..goTo(4)
      ..stepBy(1);
    await tester.pumpAndSettle();
    expect(position.value, 4, reason: "nothing comes after the last one");
  });

  testWidgets("a jump passes by what is between, and rests where it lands", (
    tester,
  ) async {
    final position = ReplayPosition(9);
    addTearDown(position.end);
    final stops = <int>{};
    position
      ..addListener(() {
        if (!position.passesBy) stops.add(position.reached);
      })
      ..goTo(8);
    await tester.pumpAndSettle();
    expect(stops, {8});

    stops.clear();
    position.stepBy(-1);
    await tester.pumpAndSettle();
    expect(stops, {7});
  });

  testWidgets("letting go rests on an event", (tester) async {
    final position = ReplayPosition(5);
    addTearDown(position.end);

    position
      ..dragBy(1.7)
      ..letGo(0);
    await tester.pumpAndSettle();
    expect(position.value, 2);
  });

  testWidgets("it can stay where it is, also on its way and while it plays", (
    tester,
  ) async {
    final position = ReplayPosition(5)..play(wait: 0);
    addTearDown(position.end);
    position.goTo(3);
    while (position.reached == 0) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    final here = position.reached;

    position
      ..play()
      ..stay();
    await tester.pumpAndSettle();
    expect(position.value, here);
    expect(position.plays, isFalse);
    expect(position.passesBy, isFalse);
  });

  testWidgets("playing goes through every event, stops at the last, and starts "
      "over from there", (tester) async {
    final position = ReplayPosition(3);
    addTearDown(position.end);

    position.play();
    expect(position.plays, isTrue);
    await tester.pumpAndSettle();
    expect(position.value, 2);
    expect(position.plays, isFalse);

    position.play();
    expect(position.value, 0);
    expect(position.plays, isTrue);
    position.stepBy(1);
    expect(position.plays, isFalse, reason: "a person took over");
    await tester.pumpAndSettle();
  });

  testWidgets("a long run plays faster, within a minute, also when it goes "
      "from page to page", (tester) async {
    final position = ReplayPosition(
      200,
      turns: {for (var event = 4; event < 200; event += 4) event},
    )..play();
    addTearDown(position.end);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 20),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 62),
    );
    expect(position.value, 199);
  });

  testWidgets("without motion it is there at once", (tester) async {
    final position = ReplayPosition(5, still: true);
    addTearDown(position.end);

    position.stepBy(1);
    expect(position.value, 1);
    await tester.pump();
  });
}
