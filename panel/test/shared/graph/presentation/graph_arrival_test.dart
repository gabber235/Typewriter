import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _cell = 40.0;

/// Boxes of two by one cells in a grid with room between them.
Widget _graphOf({
  int across = 3,
  int down = 3,
  double width = 800,
  Widget Function(String id)? body,
}) => SizedBox(
  width: width,
  height: 600,
  child: Graph(
    framing: GraphFraming.overview,
    data: GraphData(
      cellSize: _cell,
      elements: [
        for (var row = 0; row < down; row++)
          for (var column = 0; column < across; column++)
            graphElement(
              "$column $row",
              x: column * 5,
              y: row * 4,
              width: 2,
              body: body?.call("$column $row"),
            ),
      ],
      edges: const [],
    ),
  ),
);

Rect _placeOf(WidgetTester tester, String id) =>
    tester.getRect(find.bySemanticsLabel(id));

/// Just outside the left edge of [place], where only something larger reaches.
Offset _beside(Rect place) => place.centerLeft - const Offset(2, 0);

void main() {
  testWidgets("elements come one by one from top left to bottom right", (
    tester,
  ) async {
    final film = await tester.filmArrival(_graphOf());
    int comes(String id) => film.firstAt(_placeOf(tester, id).center);
    final onDiagonal = [comes("0 0"), comes("1 1"), comes("2 2")];
    expect(onDiagonal, orderedEquals([...onDiagonal]..sort()));
    expect(onDiagonal.toSet(), hasLength(3));
    expect(comes("1 0"), greaterThan(comes("0 0")));
    expect(comes("0 1"), greaterThan(comes("0 0")));
  });

  testWidgets("an element falls onto its place, and does not come up to it", (
    tester,
  ) async {
    final film = await tester.filmArrival(_graphOf(across: 1, down: 1));
    final place = _placeOf(tester, "0 0");
    final seen = [
      for (var frame = 0; frame < film.length; frame++)
        film.shows(frame, _beside(place)),
    ];
    expect(seen, contains(true), reason: "it is nearer first");
    expect(seen.last, isFalse);
    expect(seen.skip(seen.lastIndexOf(true) + 1), everyElement(isFalse));
  });

  testWidgets("the handle of a line is there no sooner than the cards it "
      "connects", (tester) async {
    const black = SizedBox.square(
      dimension: 8,
      child: ColoredBox(color: Colors.black),
    );
    final film = await tester.filmArrival(
      SizedBox(
        width: 800,
        height: 600,
        child: Graph(
          framing: GraphFraming.overview,
          data: GraphData(
            cellSize: _cell,
            elements: [
              graphElement("from", x: 0, y: 0, width: 2),
              graphElement("to", x: 10, y: 8, width: 2),
            ],
            edges: [
              GraphEdge(
                id: "line",
                source: GraphIdentifier("from"),
                target: GraphIdentifier("to"),
                color: Colors.transparent,
                handle: (_) => const Center(child: black),
              ),
            ],
          ),
        ),
      ),
    );
    final handle = tester.getCenter(find.byWidget(black));
    final cards = [
      for (final id in ["from", "to"])
        film.firstAt(_placeOf(tester, id).center),
    ];
    expect(film.firstAt(handle), greaterThanOrEqualTo(cards.max));
    expect(film.shows(film.length - 1, handle), isTrue);
  });

  testWidgets("many elements take no longer than one", (tester) async {
    final film = await tester.filmArrival(_graphOf(across: 15, down: 20));
    expect(
      ArrivalFilm.frame * film.length,
      lessThanOrEqualTo(PageArrival.takes + ArrivalFilm.frame * 4),
    );
  });

  testWidgets("an element that is pressed on its way is simply there", (
    tester,
  ) async {
    final pressed = <String>[];
    int? at;
    final film = await tester.filmArrival(
      _graphOf(
        body: (id) =>
            GestureDetector(onTap: () => pressed.add(id), child: GraphNode(id)),
      ),
      during: (frame) async {
        // It just came into sight, and is still nearer.
        if (frame == 24) {
          at = frame;
          await tester.tapAt(_placeOf(tester, "2 2").center);
        }
      },
    );
    expect(pressed, ["2 2"]);
    final place = _placeOf(tester, "2 2");
    expect(film.shows(at! + 1, place.center), isTrue);
    expect(film.restsAt(place.inflate(4)), lessThanOrEqualTo(at! + 1));
    final other = _placeOf(tester, "1 2");
    expect(film.restsAt(other.inflate(4)), greaterThan(at! + 1));
  });

  testWidgets("an element that was searched for does not fall", (tester) async {
    final film = await tester.filmArrival(
      _graphOf(),
      selection: {TestSelectableIdentifier(id: "1 1")},
    );
    bool falls(String id) => [
      for (var frame = 0; frame < film.length; frame++)
        film.shows(frame, _beside(_placeOf(tester, id))),
    ].contains(true);
    expect(falls("1 1"), isFalse);
    expect(falls("2 1"), isTrue);
  });

  testWidgets("with reduced motion nothing falls", (tester) async {
    final film = await tester.filmArrival(_graphOf(), still: true);
    final place = _placeOf(tester, "2 2");
    for (var frame = 0; frame < film.length; frame++) {
      expect(film.shows(frame, _beside(place)), isFalse);
    }
    expect(
      film.firstAt(place.center),
      film.firstAt(_placeOf(tester, "0 0").center),
    );
  });

  testWidgets("the dots swell in a wave just before the elements come", (
    tester,
  ) async {
    final film = await tester.filmArrival(_graphOf());
    final first = _placeOf(tester, "0 0");
    // The middle of a free cell has a dot.
    final scale = first.width / (2 * _cell);
    Rect dotAt(int column, int row) => Rect.fromCenter(
      center: first.topLeft + Offset(column + 0.5, row + 0.5) * _cell * scale,
      width: 12,
      height: 12,
    );
    int swells(Rect dot) {
      final sizes = [
        for (var frame = 0; frame < film.length; frame++)
          film.amountIn(frame, dot),
      ];
      expect(sizes.max, greaterThan(sizes.last), reason: "it shrinks back");
      expect(sizes.last, greaterThan(0));
      return sizes.indexOf(sizes.max);
    }

    final near = swells(dotAt(3, 1));
    final far = swells(dotAt(9, 7));
    expect(near, lessThan(far));
    expect(near, lessThan(film.restsAt(first.inflate(4))));
  });

  /// The place of the dot in a cell, counted from the first element.
  Offset dotAt(WidgetTester tester, int column, int row) {
    final first = _placeOf(tester, "0 0");
    return first.topLeft + Offset(column + 0.5, row + 0.5) * (first.width / 2);
  }

  /// Dots at the corners are as strong as they get once they are there.
  void expectNoneDimmed(WidgetTester tester, ArrivalFilm film) {
    // It is large before it is pale, so it shows as strong as it gets at once.
    int growsStrongIn(Offset dot) {
      final seen = [
        for (var frame = 0; frame < film.length; frame++)
          film.lightAt(frame, dot),
      ];
      final strong = seen.indexWhere((light) => light <= seen.min + 2);
      return strong - seen.indexWhere((light) => light < seen.first - 2);
    }

    for (final (column, row) in const [(-10, -2), (-6, -2), (0, -2), (22, 7)]) {
      expect(
        growsStrongIn(dotAt(tester, column, row)),
        lessThanOrEqualTo(1),
        reason: "the dot at $column $row",
      );
    }
  }

  testWidgets("no light dims the dots, near or far", (tester) async {
    final film = await tester.filmArrival(_graphOf(width: 1500));
    expectNoneDimmed(tester, film);
  });

  Future<void> expectCoverDoesNotDim(WidgetTester tester, Widget cover) async {
    final loaded = ValueNotifier(false);
    addTearDown(loaded.dispose);
    final film = await tester.filmArrival(
      ValueListenableBuilder(
        valueListenable: loaded,
        builder: (context, loaded, _) => StateSwitch(
          content: loaded ? _graphOf(width: 1500) : null,
          cover: loaded ? null : cover,
        ),
      ),
      during: (frame) async => loaded.value = true,
    );
    expectNoneDimmed(tester, film);
  }

  testWidgets("a cover gives way to the dots as they come", (tester) async {
    await expectCoverDoesNotDim(
      tester,
      const ColoredBox(
        color: Colors.white,
        child: SizedBox(width: 1500, height: 600),
      ),
    );
  });

  testWidgets("a cover of shapes gives way to the dots as well", (
    tester,
  ) async {
    await expectCoverDoesNotDim(
      tester,
      const Ghost(child: SizedBox(width: 1500, height: 600)),
    );
  });

  testWidgets("a card covers the dots below it from its first frame", (
    tester,
  ) async {
    final film = await tester.filmArrival(_graphOf());
    for (final id in const ["0 0", "1 1", "2 2"]) {
      final place = _placeOf(tester, id);
      // The dot in its first cell, and a place of the card without one.
      final dot = place.topLeft + Offset(place.width / 4, place.height / 2);
      final between = dot + Offset(place.width / 8, 0);
      for (var frame = film.firstAt(between); frame < film.length; frame++) {
        expect(
          film.lightAt(frame, dot),
          closeTo(film.lightAt(frame, between), 3),
          reason: "$id in frame $frame",
        );
      }
    }
  });

  testWidgets("a new element falls onto a page that stands, with its shadow", (
    tester,
  ) async {
    final more = ValueNotifier(false);
    addTearDown(more.dispose);
    await tester.filmArrival(
      ValueListenableBuilder(
        valueListenable: more,
        builder: (context, more, _) => _graphOf(down: more ? 3 : 2),
      ),
    );
    final known = _placeOf(tester, "0 1");
    final film = await tester.filmChange(() => more.value = true);
    final place = _placeOf(tester, "0 2");
    final below = place.bottomCenter + Offset(place.width / 8, 12);
    final lights = [
      for (var frame = 0; frame < film.length; frame++)
        film.lightAt(frame, below),
    ];
    expect(lights.min, lessThan(lights.last - 5), reason: "its shadow");
    expect(
      [
        for (var frame = 0; frame < film.length; frame++)
          film.shows(frame, _beside(place)),
      ],
      contains(true),
      reason: "it is nearer first",
    );
    expect(_placeOf(tester, "0 1"), known);
    for (var frame = 0; frame < film.length; frame++) {
      expect(film.shows(frame, _beside(known)), isFalse);
      expect(film.shows(frame, known.center), isFalse);
    }
  });

  testWidgets("a new element covers the dots below it, and lands when chosen", (
    tester,
  ) async {
    final more = ValueNotifier(false);
    addTearDown(more.dispose);
    await tester.filmArrival(
      ValueListenableBuilder(
        valueListenable: more,
        builder: (context, more, _) => _graphOf(down: more ? 3 : 2),
      ),
      selection: {TestSelectableIdentifier(id: "0 2")},
    );
    final film = await tester.filmChange(() => more.value = true);
    final place = _placeOf(tester, "0 2");
    expect([
      for (var frame = 0; frame < film.length; frame++)
        film.shows(frame, _beside(place)),
    ], contains(true));
    final dot = place.topLeft + Offset(place.width / 4, place.height / 2);
    final between = dot + Offset(place.width / 8, 0);
    for (var frame = 1; frame < film.length; frame++) {
      expect(
        film.lightAt(frame, dot),
        closeTo(film.lightAt(frame, between), 3),
        reason: "frame $frame",
      );
    }
  });

  testWidgets("the outline and the note of what happened come with its card", (
    tester,
  ) async {
    const id = GraphIdentifier("card");
    final film = await tester.filmArrival(
      SizedBox(
        width: 800,
        height: 600,
        child: Graph(
          framing: GraphFraming.overview,
          data: GraphData(
            cellSize: _cell,
            elements: [
              graphElement("first", width: 2),
              graphElement("card", x: 12, y: 9, width: 2),
            ],
            edges: const [],
          ),
          trail: GraphTrail.of(
            ways: const [
              GraphWay(
                id: "run",
                steps: [GraphStep(id: "1", element: id)],
              ),
            ],
          ),
          noteOf: (_, element) => element == id
              ? const ColoredBox(
                  color: Colors.white,
                  child: SizedBox(width: 60, height: 20),
                )
              : null,
        ),
      ),
    );
    final place = _placeOf(tester, "card");
    // The film is dark. It stands there before they come, as it does where the
    // card will be.
    for (final (what, at) in [
      ("outline", place.topCenter - const Offset(0, 4)),
      ("note", place.bottomLeft + const Offset(24, 17)),
    ]) {
      final lights = [
        for (var frame = 0; frame < film.length; frame++)
          film.lightAt(frame, at),
      ];
      expect(lights.last, greaterThan(120), reason: what);
      expect(lights.min, lessThan(30), reason: what);
    }
  });

  testWidgets("what stands in another element lands as one with it", (
    tester,
  ) async {
    final film = await tester.filmArrival(
      SizedBox(
        width: 800,
        height: 600,
        child: Graph(
          framing: GraphFraming.overview,
          data: GraphData(
            cellSize: _cell,
            elements: [
              graphElement("host", width: 8, height: 4),
              graphElement(
                "part",
                x: 5,
                y: 2,
                width: 2,
                priority: 1,
                body: const GraphNode("part", color: Colors.red),
              ),
            ],
            edges: const [],
          ),
        ),
      ),
    );
    // It keeps its distance from the middle of the host as that comes nearer,
    // so nothing of it is ever nearer to the middle than in the end.
    final part = _placeOf(tester, "part");
    expect(
      film.firstAt(part.center),
      film.firstAt(_placeOf(tester, "host").center),
    );
  });
}
