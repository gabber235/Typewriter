import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

final _noon = DateTime(2026, 12, 29, 12);

skir.ResourceId _entry(String name) => skir.ResourceId(value: "entry:$name");

XRayTrigger _trigger(String entry, [String event = "join"]) =>
    XRayTrigger(entry: _entry(entry), event: event);

XRayMoment _moment(String name, num second, {Set<String> after = const {}}) =>
    XRayMoment(
      id: "$name at $second",
      entry: _entry(name),
      at: _noon.add(Duration(milliseconds: (second * 1000).round())),
      causes: after,
    );

/// A run of [names] that begins at [second], one after the other.
XRayPath _run(List<String> names, num second, {String event = "join"}) =>
    XRayPath(
      trigger: _trigger(names.first, event),
      run: "$event of ${names.first} at $second",
      moments: [for (final name in names) _moment(name, second)],
    );

List<String> _entriesOf(XRayMemory memory, XRayTrigger trigger) => [
  for (final moment in memory.paths[trigger]?.moments ?? const <XRayMoment>[])
    moment.entry.value.substring("entry:".length),
];

void main() {
  const nothing = XRayMemory();

  test("the same trigger replaces its path, and another leaves it alone", () {
    final memory = nothing
        .heard([
          _run(["bell", "welcome"], 0),
        ])
        .heard([
          _run(["gate", "guard"], 10),
        ])
        .heard([
          _run(["bell", "storm"], 20),
        ]);

    expect(_entriesOf(memory, _trigger("bell")), ["bell", "storm"]);
    expect(_entriesOf(memory, _trigger("gate")), ["gate", "guard"]);
  });

  test("entering and leaving one audience are two triggers", () {
    final memory = nothing
        .heard([
          _run(["harbour", "welcome"], 0, event: "enter"),
        ])
        .heard([
          _run(["harbour", "farewell"], 10, event: "leave"),
        ]);

    expect(memory.paths, hasLength(2));
  });

  test("a path goes on while its run does, and what the game forgot of it "
      "stays", () {
    final begins = _run(["bell"], 0);
    final memory = nothing.heard([begins]).heard([
      begins.copyWith(moments: [_moment("welcome", 4)]),
    ]);

    expect(_entriesOf(memory, _trigger("bell")), ["bell", "welcome"]);
  });

  test("a path knows that its beginning is gone, unless it was heard "
      "before", () {
    final begins = _run(["bell"], 0);
    final late = begins.copyWith(moments: [_moment("welcome", 4)], cut: true);
    bool cut(XRayMemory memory) => memory.paths[_trigger("bell")]!.path.cut;

    expect(cut(nothing.heard([late])), isTrue);
    expect(cut(nothing.heard([begins]).heard([late])), isFalse);
    final cleared = nothing.heard([begins]).clear([_trigger("bell")]);
    expect(
      cut(
        cleared.heard([
          begins.copyWith(moments: [...begins.moments, _moment("welcome", 4)]),
        ]),
      ),
      isTrue,
      reason: "a person cleared the beginning",
    );
  });

  test("a path stays when the game tells of it no more, or of an earlier "
      "run", () {
    final memory = nothing.heard([
      _run(["bell", "storm"], 20),
    ]);

    expect(memory.heard(const []), memory);
    expect(
      memory.heard([
        _run(["bell", "welcome"], 0),
      ]),
      memory,
    );
  });

  group("clearing a path", () {
    final bell = _trigger("bell");
    final told = _run(["bell", "welcome"], 0);
    final cleared = nothing
        .heard([
          told,
          _run(["gate"], 1),
        ])
        .clear([bell]);

    test("takes only that one away, also while the game still tells of it", () {
      final memory = cleared.heard([told]);
      expect(memory.paths.keys, [_trigger("gate")]);
    });

    test("leaves room for what happens after that", () {
      final goesOn = told.copyWith(
        moments: [...told.moments, _moment("storm", 5)],
      );
      expect(_entriesOf(cleared.heard([goesOn]), bell), ["storm"]);
      final again = cleared.heard([
        _run(["bell", "welcome"], 60),
      ]);
      expect(_entriesOf(again, bell), ["bell", "welcome"]);
    });
  });

  test("a trigger that keeps running counts, and begins anew after a rest", () {
    var memory = nothing;
    for (var time = 0; time < 10; time++) {
      memory = memory.heard([
        _run(["tick"], time * 0.1),
      ]);
    }
    final kept = memory.paths[_trigger("tick")]!;
    expect(kept.times, 10);
    expect(kept.perSecond, closeTo(10, 0.01));

    memory = memory.heard([
      _run(["tick"], 30),
    ]);
    expect(memory.paths[_trigger("tick")]!.times, 1);
  });
}
