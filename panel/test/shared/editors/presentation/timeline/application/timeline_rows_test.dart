import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const lanes = TimelineLanes(height: 52, gap: 8, padding: 10);
  const first = TimelineIdentifier("first");
  const second = TimelineIdentifier("second");
  final data = timeline()
      .track(
        id: "first",
        elements: [
          .segment("holder", 0, 100, [
            .segment("one", 0, 40),
            .segment("two", 20, 60),
          ]),
        ],
      )
      .track(id: "second", elements: [.segment("alone", 0, 100)])
      .build()
      .layout();
  TimelineRows rowsAt(double scale, [int track = 0]) =>
      TimelineRows.of(data.tracks[track], lanes.at(scale));

  test("a normal row has the measures of its style", () {
    expect(rowsAt(1, 1).height, 72);
    expect(rowsAt(1).height, 3 * 52 + 2 * 8 + 20);
  });

  test("a row never gets lower than a line of text needs", () {
    expect(rowsAt(0.01, 1).height, lessThan(30));
    expect(rowsAt(0.01, 1).heights.single, lanes.lowest);
    final large = TimelineRows.of(
      data.tracks[1],
      lanes.forText(const TextScaler.linear(2)).at(0.01),
    );
    expect(large.heights.single, greaterThan(24 * 1.2));
  });

  test("what is in another folds to marks while its owner stays readable", () {
    final low = rowsAt(0.01);
    expect(low.heights.first, lanes.lowest);
    expect(low.heights.skip(1), everyElement(lessThan(8)));
    expect(low.heights.skip(1), everyElement(greaterThan(3)));
  });

  test("a row that also has a block of its own does not fold", () {
    final mixed = timeline()
        .track(
          elements: [
            .segment("holder", 0, 100, [.segment("held", 0, 40)]),
            .segment("over", 90, 130),
            .segment("also over", 95, 120),
          ],
        )
        .build()
        .layout();
    final track = mixed.tracks.single;
    final own = track.placements.map((it) => it.lane).toSet();
    final rows = TimelineRows.of(track, lanes.at(0.01));
    for (final lane in own) {
      expect(rows.heights[lane], lanes.lowest);
    }
  });

  test("a track gets taller without a jump and never turns back", () {
    var before = rowsAt(0.2).height;
    for (var scale = 0.2; scale < 6; scale += 0.01) {
      final height = rowsAt(scale).height;
      expect(height, greaterThanOrEqualTo(before));
      expect(height - before, lessThan(6));
      before = height;
    }
  });

  test("every height a person drags to is one the track can have", () {
    for (final height in [50.0, 90.0, 192.0, 400.0]) {
      final scale = lanes.scaleFor(data.tracks.first, height);
      expect(rowsAt(scale).height, closeTo(height, 0.1));
    }
  });

  test("a lane is where it was put, also between two and beyond the last", () {
    final rows = rowsAt(0.5);
    for (final lane in [-0.5, 0.0, 0.4, 1.0, 2.7, 3.0, 4.5]) {
      expect(rows.laneAt(rows.at(lane)), closeTo(lane, 0.001));
    }
  });

  test("all together keep the differences between tracks, also after the "
      "lowest", () {
    final heights = const TimelineHeights()
        .withOwn(first, 2)
        .withAll(0.1)
        .withAll(1);
    expect(heights.of(first), 2);
    expect(heights.of(second), 1);
    expect(heights.withOwn(first, null).areNormal, isTrue);
  });

  test("a place on the rows stays at its height of the view", () {
    TimelineStack stack(TimelineHeights heights) =>
        TimelineStack(data, (track) => lanes.at(heights.of(track)));
    final normal = stack(const TimelineHeights());
    // In the middle of the only block of the second track.
    final y = normal.topOf(second)! + 10 + 26;
    final place = normal.placeAt(y);
    final low = stack(const TimelineHeights(all: 0.1));

    expect(normal.yOf(place), closeTo(y, 0.001));
    expect(
      low.yOf(place),
      closeTo(low.topOf(second)! + low.heightOf(second)! / 2, 0.001),
    );
  });
}
