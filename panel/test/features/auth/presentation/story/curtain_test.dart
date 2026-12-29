import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/features/auth/presentation/story/story.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const windows = [
    Size(1600, 1000),
    Size(1280, 720),
    Size(2560, 1080),
    Size(1000, 1400),
    Size(390, 844),
  ];

  for (final tale in storyTales) {
    testWidgets("nothing is seen through the curtain of ${tale.name}", (
      tester,
    ) async {
      final pixels = (await tester.runAsync(Pixels.painted))!;
      final easel = Easel(pixels);
      final scene = tale.scene(pixels);
      final take = Take(at: tale.ends, life: tale.ends, chosen: 0);
      // Holes are found on a quarter of the size as well, and much sooner.
      const scale = 0.25;
      for (final window in windows) {
        _draw((canvas) {
          easel.draw(
            canvas,
            window,
            stage: Offset.zero & window,
            inside: Offset.zero & window,
            scene: scene,
            take: take,
            page: StoryColors.words,
          );
        }).dispose();
        for (final time in const [-0.1, 0.0, 0.1]) {
          final picture = _draw((canvas) {
            canvas.scale(scale);
            tale.curtain.draw(easel, canvas, window, time);
          });
          final open = await tester.runAsync(
            () => _open(picture, window * scale),
          );
          picture.dispose();
          expect(open, 0, reason: "$window at $time");
        }
      }
    });
  }
}

ui.Picture _draw(void Function(Canvas canvas) draw) {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  return recorder.endRecording();
}

/// How many pixels of a [picture] something shows through.
Future<int> _open(ui.Picture picture, Size size) async {
  final image = await picture.toImage(size.width.floor(), size.height.floor());
  final bytes = (await image.toByteData())!;
  image.dispose();
  var open = 0;
  for (var i = 3; i < bytes.lengthInBytes; i += 4) {
    if (bytes.getUint8(i) < 255) open++;
  }
  return open;
}
