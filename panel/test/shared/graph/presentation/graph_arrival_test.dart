import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _cell = 40.0;

/// Boxes of two by one cells in a grid with room between them.
Widget _graphOf({
  int across = 3,
  int down = 3,
  Widget Function(String id)? body,
}) => SizedBox(
  width: 800,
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

  testWidgets("only what is new falls onto a page that stands", (tester) async {
    final more = ValueNotifier(false);
    addTearDown(more.dispose);
    await tester.filmArrival(
      ValueListenableBuilder(
        valueListenable: more,
        builder: (context, more, _) => _graphOf(down: more ? 3 : 2),
      ),
    );
    final before = _placeOf(tester, "0 0");
    more.value = true;
    await tester.pump();
    var frames = 0;
    while (tester.hasRunningAnimations && frames++ < 60) {
      await tester.pump(ArrivalFilm.frame);
      expect(
        tester.layers.whereType<TransformLayer>().where(
          (layer) => (layer.transform?.getMaxScaleOnAxis() ?? 1) > 1.001,
        ),
        hasLength(lessThanOrEqualTo(3)),
      );
      expect(_placeOf(tester, "0 0"), before);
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
