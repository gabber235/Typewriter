import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/features/auth/presentation/story/story.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// White ground that somebody looks down on, with a wall on it and a sun that
/// comes from behind that.
class _Yard extends Scene {
  _Yard(super.pixels, {required this.lamp}) {
    for (var x = -8; x < 9; x++) {
      for (var z = -8; z < 9; z++) {
        blocks.set(x, -1, z, "white wool");
      }
    }
    for (var z = -8; z < 9; z++) {
      for (var y = 0; y < 3; y++) {
        blocks.set(-4, y, z, "white wool");
      }
    }
    blocks.build(inside: (0, 4, 0), outside: true);
  }

  static final _sun = Lamp.sun(
    const Spot(x: -1, y: 1, z: 0),
    const Color(0xFFFFFFFF),
  );

  /// How strong the sun is.
  final double lamp;

  @override
  Tale get tale => storyTales.first;

  @override
  late final Blocks blocks = Blocks(pixels, [_sun]);

  @override
  List<Thing> get things => const [];

  @override
  void play(Take take) {
    shot = const Shot(
      eye: Spot(x: 0, y: 12, z: 0.01),
      look: Spot(x: 0, y: 0, z: 0),
      wide: 0.5,
      high: 0.5,
    );
    light = Light(
      lamps: [_sun],
      strengths: [lamp],
      air: 0.6,
      tint: const Color(0xFFFFFFFF),
    );
  }
}

void main() {
  /// How light the ground is at some places from the foot of the wall away.
  Future<List<int>> groundOf(WidgetTester tester, {required double sun}) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    addTearDown(pixels.dispose);
    const size = Size(400, 400);
    final recorder = ui.PictureRecorder();
    Easel(pixels).draw(
      Canvas(recorder),
      size,
      stage: Offset.zero & size,
      inside: Offset.zero & size,
      scene: _Yard(pixels, lamp: sun),
      take: const Take(at: 1, life: 1, chosen: 0),
      page: const Color(0xFFFFFFFF),
    );
    final bytes = (await tester.runAsync(() async {
      final image = await recorder.endRecording().toImage(400, 400);
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    }))!;
    // The mean of a few pixels, for wool is not all the same.
    return [
      for (var x = 100; x < 400; x += 12)
        [
              for (var dx = 0; dx < 12; dx++)
                for (var dy = 0; dy < 12; dy++)
                  bytes.getUint8(((200 + dy) * 400 + x + dx) * 4),
            ].reduce((a, b) => a + b) ~/
            144,
    ];
  }

  testWidgets("the shadow of a wall goes over softly into the sun", (
    tester,
  ) async {
    final ground = await groundOf(tester, sun: 0.35);
    final dark = ground.reduce(min);
    final light = ground.reduce(max);
    final between = ground.where(
      (at) =>
          at > dark + (light - dark) * 0.2 && at < light - (light - dark) * 0.2,
    );
    expect(light - dark, greaterThan(40));
    expect(between.length, greaterThanOrEqualTo(2), reason: "$ground");
  });

  testWidgets("without a sun it is only darker at the foot of a wall", (
    tester,
  ) async {
    final ground = await groundOf(tester, sun: 0);
    final foot = ground.reduce(min);
    expect(ground.indexOf(foot), lessThan(6), reason: "$ground");
    expect(ground.last - foot, greaterThan(15), reason: "$ground");
  });
}
