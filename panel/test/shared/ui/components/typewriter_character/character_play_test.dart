import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _size = Size(200, 160);
const _frame = Duration(microseconds: 16667);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LottieComposition file;

  /// The most one frame of the character on its own changes.
  var fastest = 0.0;
  setUpAll(() async {
    file = await LottieComposition.fromByteData(
      await rootBundle.load("assets/typewriter_character.json"),
    );
    for (final act in TypewriterAct.values) {
      final play = CharacterPlay(file)..perform(act);
      var before = await _look(play);
      for (var frame = 0; frame < 120; frame++) {
        play.advance(_frame);
        final now = await _look(play);
        fastest = max(fastest, _difference(before, now));
        before = now;
      }
      play.dispose();
    }
  });

  CharacterPlay playing(TypewriterAct act) {
    final play = CharacterPlay(file)..perform(act);
    addTearDown(play.dispose);
    return play;
  }

  for (final from in TypewriterAct.values) {
    test("nothing jumps when something else cuts into ${from.name}", () async {
      final cuts = <String, void Function(CharacterPlay play)>{
        for (final to in TypewriterAct.values)
          if (to != from) to.name: (play) => play.perform(to),
        "a press": (play) => play.press(),
      };
      for (final MapEntry(key: name, value: cut) in cuts.entries) {
        // While it celebrates, while a line is typed and while it goes back.
        for (final after in const [7, 35, 58, 100, 170]) {
          final play = playing(from);
          await _run(play, after);
          final before = await _look(play);
          cut(play);
          final now = await _look(play);
          expect(
            _difference(before, now),
            0,
            reason: "$name after $after frames",
          );
          play.advance(_frame);
          expect(
            _difference(now, await _look(play)),
            lessThan(fastest * 1.5),
            reason: "the frame after $name, after $after frames",
          );
        }
      }
    });
  }

  test("a new act is reached, whatever it cut into", () async {
    final straight = playing(TypewriterAct.failed);
    await _run(straight, 100);
    final cut = playing(TypewriterAct.loading);
    await _run(cut, 47);
    cut.perform(TypewriterAct.failed);
    await _run(cut, 100);
    expect(_difference(await _look(straight), await _look(cut)), lessThan(0.1));
  });

  test("it is at work again after a press", () async {
    final play = playing(TypewriterAct.loading);
    await _run(play, 60);
    play.press();
    await _run(play, 62);
    // Two moments in a row differ only while it types.
    final resumed = playing(TypewriterAct.loading);
    await _run(play, 60);
    await _run(resumed, 60);
    expect(_difference(await _look(play), await _look(resumed)), lessThan(1));
  });

  test("it looks where it is told to", () async {
    final ahead = playing(TypewriterAct.idle);
    final aside = playing(TypewriterAct.idle)..lookingAt = const Offset(1, 0);
    await _run(ahead, 60);
    await _run(aside, 60);
    expect(_difference(await _look(ahead), await _look(aside)), isNot(0));
  });

  test("easing leaves the drawn motion alone", () async {
    final drawn = LottieDrawable(file, frameRate: FrameRate.max);
    final typing = file.getMarker("typing")!;
    // Halfway a stroke, where the easing of the file shows most.
    for (final frame in const [30, 52, 111, 270]) {
      final alone = playing(TypewriterAct.loading);
      await _run(alone, frame);
      drawn.setProgress(
        (typing.startFrame + frame * _frame.inMicroseconds * 60 / 1e6) /
            file.durationFrames,
      );
      expect(
        _difference(
          await _look(alone),
          await _picture((canvas) => drawn.draw(canvas, Offset.zero & _size)),
        ),
        lessThan(0.05),
        reason: "at frame $frame",
      );
    }
  });
}

/// Shows [frames] of [play], which only knows what was on screen from drawing.
Future<void> _run(CharacterPlay play, int frames) async {
  for (var frame = 0; frame < frames; frame++) {
    play.advance(_frame);
    final recorder = PictureRecorder();
    play.draw(Canvas(recorder), _size);
    recorder.endRecording().dispose();
  }
}

Future<Uint8List> _look(CharacterPlay play) =>
    _picture((canvas) => play.draw(canvas, _size));

Future<Uint8List> _picture(void Function(Canvas canvas) draw) async {
  final recorder = PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    _size.width.toInt(),
    _size.height.toInt(),
  );
  final bytes = await image.toByteData();
  picture.dispose();
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// How far two pictures are apart on average, from 0 to 255.
double _difference(Uint8List a, Uint8List b) {
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}
