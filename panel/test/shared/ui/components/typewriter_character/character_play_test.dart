import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _size = Size(200, 160);
const _frame = Duration(microseconds: 16667);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LottieComposition file;

  setUpAll(() async {
    file = await LottieComposition.fromByteData(
      await rootBundle.load("assets/typewriter_character.json"),
    );
  });

  CharacterPlay playing(TypewriterAct act) {
    final play = CharacterPlay(file)..perform(act);
    addTearDown(play.dispose);
    return play;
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

  test("cutting from loading to failed holds still at the cut and moves "
      "smoothly a frame later", () async {
    final play = playing(TypewriterAct.loading);
    await _run(play, 47);
    final before = await _look(play);

    play.perform(TypewriterAct.failed);
    final atCut = await _look(play);
    expect(_difference(before, atCut), 0);

    play.advance(_frame);
    final step = _difference(atCut, await _look(play));
    expect(step, greaterThan(0));
    expect(step, lessThan(18));
  });

  test("it hops on top of what it does", () async {
    // The plug and the wall stay in sight.
    final pressed = playing(TypewriterAct.reconnecting);
    final alone = playing(TypewriterAct.reconnecting);
    for (final play in [pressed, alone]) {
      await _run(play, 60);
    }
    pressed.press();
    expect(_difference(await _look(pressed), await _look(alone)), 0);
    for (final (frames, hops) in const [(12, true), (60, false)]) {
      for (final play in [pressed, alone]) {
        await _run(play, frames);
      }
      expect(
        _difference(await _look(pressed), await _look(alone)),
        hops ? isPositive : 0,
      );
    }
  });

  test("it finishes what it does only once before it hops", () async {
    final pressed = playing(TypewriterAct.succeeded)..press();
    final alone = playing(TypewriterAct.succeeded);
    await _run(pressed, 12);
    await _run(alone, 12);
    expect(_difference(await _look(pressed), await _look(alone)), 0);
  });

  test("what is in its roller keeps up with it", () {
    final play = playing(TypewriterAct.succeeded);
    var farthest = 0.0;
    for (var frame = 0; frame < 60; frame++) {
      play.advance(_frame);
      final roller = play.rollerMoved;
      play.draw(Canvas(PictureRecorder()), _size);
      expect(roller, play.rollerMoved, reason: "frame $frame");
      farthest = max(farthest, roller.getTranslation().y.abs());
    }
    expect(farthest, greaterThan(20), reason: "it jumps");
  });

  test("it looks where it is told to", () async {
    final ahead = playing(TypewriterAct.idle);
    final aside = playing(TypewriterAct.idle)..lookingAt = const Offset(1, 0);
    await _run(ahead, 60);
    await _run(aside, 60);
    expect(_difference(await _look(ahead), await _look(aside)), isNot(0));
  });

  test("it does not look at a secret, wherever the pointer goes", () async {
    final ahead = playing(TypewriterAct.coveringEyes);
    final aside = playing(TypewriterAct.coveringEyes)
      ..lookingAt = const Offset(1, 0);
    await _run(ahead, 60);
    await _run(aside, 60);
    expect(_difference(await _look(ahead), await _look(aside)), 0);
  });

  test("easing leaves the drawn motion alone", () async {
    final drawn = LottieDrawable(file, frameRate: FrameRate.max);
    final typing = file.getMarker("loading on")!;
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

/// Lets [frames] of [play] pass. It only knows what was on screen from drawing,
/// so the frame it starts from and the one it ends at are drawn.
Future<void> _run(CharacterPlay play, int frames) async {
  _draw(play);
  for (var frame = 0; frame < frames; frame++) {
    play.advance(_frame);
  }
  _draw(play);
}

void _draw(CharacterPlay play) {
  final recorder = PictureRecorder();
  play.draw(Canvas(recorder), _size);
  recorder.endRecording().dispose();
}

Future<Uint8List> _look(CharacterPlay play, [Size size = _size]) =>
    _picture((canvas) => play.draw(canvas, size), size);

Future<Uint8List> _picture(
  void Function(Canvas canvas) draw, [
  Size size = _size,
]) async {
  final recorder = PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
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
