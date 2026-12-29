import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Widget timeline({int tracks = 4}) => CueTimeline([
    for (var track = 0; track < tracks; track++) ...[
      CueSpec.segment("Early $track", track: "Track $track", from: 0, to: 60),
      CueSpec.segment("Late $track", track: "Track $track", from: 80, to: 200),
      CueSpec.keyframe("Mark $track", track: "Track $track", at: 230),
    ],
  ]);

  Rect placeOf(WidgetTester tester, String name) => tester.getRect(
    find.byWidgetPredicate(
      (widget) => widget is TimelineCue && widget.appearance.label == name,
    ),
  );

  /// A place in the upper part of a block, away from its words.
  Offset along(Rect place, double share) =>
      Offset(place.left + place.width * share, place.top + 5);

  testWidgets("the blocks of a track are drawn from left to right", (
    tester,
  ) async {
    final film = await tester.filmArrival(timeline());
    final early = placeOf(tester, "Early 0");
    final late = placeOf(tester, "Late 0");
    final reached = [
      for (final place in [early, late])
        for (final share in const [0.1, 0.5, 0.9])
          film.firstAt(along(place, share)),
    ];
    expect(reached[0], lessThan(reached[2]));
    expect(reached[3], lessThan(reached[5]));
    expect(reached[0], lessThan(reached[3]));
    final mark = placeOf(tester, "Mark 0");
    expect(film.restsAt(mark), greaterThan(reached[3]));
  });

  testWidgets("a block keeps its place while it is drawn", (tester) async {
    final place = <Rect>{};
    await tester.filmArrival(
      timeline(),
      during: (frame) async {
        // The first frames only find out how much there is to show.
        if (frame > 4) place.add(placeOf(tester, "Late 2"));
      },
    );
    expect(place, hasLength(1));
  });

  testWidgets("one track comes after the other", (tester) async {
    final film = await tester.filmArrival(timeline());
    final starts = [
      for (var track = 0; track < 4; track++)
        film.firstAt(along(placeOf(tester, "Late $track"), 0.1)),
    ];
    expect(starts, orderedEquals([...starts]..sort()));
    expect(starts.toSet().length, greaterThanOrEqualTo(3));
    // A header lands while the blocks beside it are drawn.
    final header = tester.getRect(find.text("Track 0"));
    expect(
      film.restsAt(header),
      lessThan(film.restsAt(placeOf(tester, "Late 0"))),
    );
  });

  testWidgets("what lies partly or wholly out of sight comes along", (
    tester,
  ) async {
    await tester.filmArrival(
      CueTimeline([
        const CueSpec.segment("Long", track: "Track", from: 0, to: 90000),
        const CueSpec.segment("Beyond", track: "Other", from: 120, to: 90000),
        for (var at = 0; at < 4000; at += 40)
          CueSpec.segment("At $at", track: "More", from: at, to: at + 30),
      ]),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets("many tracks take no longer than a few", (tester) async {
    final film = await tester.filmArrival(timeline(tracks: 30));
    expect(
      ArrivalFilm.frame * film.length,
      lessThanOrEqualTo(PageArrival.takes + ArrivalFilm.frame * 4),
    );
  });

  testWidgets("a block that is pressed on its way is simply there", (
    tester,
  ) async {
    const at = 24;
    final film = await tester.filmArrival(
      timeline(),
      during: (frame) async {
        if (frame == at) {
          await tester.tapAt(along(placeOf(tester, "Late 3"), 0.9));
        }
      },
    );
    expect(film.shows(at - 1, along(placeOf(tester, "Late 3"), 0.9)), isFalse);
    expect(film.shows(at + 1, along(placeOf(tester, "Late 3"), 0.9)), isTrue);
  });

  testWidgets("a block that was searched for is not drawn", (tester) async {
    final film = await tester.filmArrival(
      timeline(),
      selection: {TestSelectableIdentifier(id: "Late 3")},
    );
    int comes(String name) => film.firstAt(along(placeOf(tester, name), 0.9));
    expect(comes("Late 3"), lessThan(comes("Late 2")));
  });

  testWidgets("with reduced motion everything comes at once", (tester) async {
    final film = await tester.filmArrival(timeline(), still: true);
    expect({
      for (var track = 0; track < 4; track++)
        for (final share in const [0.1, 0.9])
          film.firstAt(along(placeOf(tester, "Late $track"), share)),
    }, hasLength(1));
  });
}
