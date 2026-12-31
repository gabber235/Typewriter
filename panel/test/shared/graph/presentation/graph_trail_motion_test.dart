import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

GraphIdentifier _id(String name) => GraphIdentifier(name);

/// A way from "a>b>c", each led to by the one before it.
GraphWay _way(String way, {String run = "1", String id = "bell"}) {
  final names = way.split(">");
  return GraphWay(
    id: id,
    run: run,
    steps: [
      for (final (index, name) in names.indexed)
        GraphStep(
          id: "$index",
          element: _id(name),
          after: {if (index > 0) "${index - 1}"},
          lines: {if (index > 0) "${names[index - 1]}>$name"},
        ),
    ],
  );
}

void main() {
  late GraphTrailMotion motion;

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    motion = GraphTrailMotion(tester);
    addTearDown(motion.dispose);
    motion.follow(GraphTrail.of(), still: false);
  }

  /// Lets every light come to rest, as a test may not end while one moves.
  Future<void> rest(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 3));

  void show(List<GraphWay> ways, {bool still = false}) =>
      motion.follow(GraphTrail.of(ways: ways), still: still);

  testWidgets("light goes from each step to the next, once, and then rests", (
    tester,
  ) async {
    await start(tester);
    show([_way("a>b>c")]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(motion.travels.map((it) => it.$1), ["a>b"]);
    expect(motion.sinceArrival(_id("a")), greaterThan(0));
    expect(motion.sinceArrival(_id("b")), lessThan(0));

    await tester.pump(const Duration(seconds: 3));
    expect(motion.moves, isFalse);
    expect(motion.sinceArrival(_id("b")), isNull);
  });

  testWidgets("a way that goes on only lights what is new", (tester) async {
    await start(tester);
    show([_way("a>b")]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));

    show([_way("a>b>c")]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(motion.travels.map((it) => it.$1), ["b>c"]);
    expect(motion.sinceArrival(_id("a")), isNull);
    await rest(tester);
  });

  testWidgets("what is there when a graph opens does not move, nor what is "
      "taken again and again", (tester) async {
    await tester.pumpWidget(const SizedBox());
    motion = GraphTrailMotion(tester);
    addTearDown(motion.dispose);
    show([_way("a>b")]);
    expect(motion.moves, isFalse);

    show([_way("a>b", run: "")]);
    expect(motion.moves, isFalse);
  });

  testWidgets("nothing moves for who wants no motion", (tester) async {
    await start(tester);
    show([_way("a>b")], still: true);
    expect(motion.moves, isFalse);
    expect(motion.sinceArrival(_id("b")), isNull);
  });

  testWidgets("two ways at once both move, and a long one takes no longer "
      "than a person looks", (tester) async {
    await start(tester);
    show([
      _way("a>b"),
      _way([for (var step = 0; step < 30; step++) "s$step"].join(">"), id: "x"),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(motion.plays, hasLength(2));
    expect(motion.sinceArrival(_id("s29")), greaterThan(-2));
    await rest(tester);
  });
}
