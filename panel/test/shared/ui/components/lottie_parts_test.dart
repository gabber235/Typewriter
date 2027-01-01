import "dart:convert";
import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const size = Size(350, 320);
  late LottieComposition file;

  setUpAll(() async {
    file = await LottieComposition.fromByteData(
      ByteData.sublistView(
        File("assets/typewriter_character.json").readAsBytesSync(),
      ),
    );
  });

  /// The file without a width either for what has no height. The package leaves
  /// a thin line of that, where there should be nothing.
  Future<LottieComposition> flatIsGone() async {
    final told = jsonDecode(
      File("assets/typewriter_character.json").readAsStringSync(),
    ) as Map<String, Object?>;
    for (final layer in told["layers"]! as List) {
      final size = layer["ks"]["s"];
      if (size["a"] != 1) continue;
      final keys = size["k"] as List;
      size["k"] = [
        for (final key in keys) ...[
          key,
          // What came before still goes to its own size.
          if (key["h"] == 1 && (key["s"] as List).contains(0))
            {
              ...key,
              "s": const [0, 0],
            },
        ],
      ];
    }
    final bytes = utf8.encode(jsonEncode(told));
    return LottieComposition.fromByteData(ByteData.sublistView(bytes));
  }

  Future<Uint8List> look(void Function(Canvas canvas) draw) async {
    final recorder = PictureRecorder();
    draw(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width ~/ 1, size.height ~/ 1);
    final bytes = await image.toByteData();
    image.dispose();
    picture.dispose();
    return bytes!.buffer.asUint8List();
  }

  test("it looks as the file says, in every part", () async {
    final parts = LottieParts(file);
    final told = LottieDrawable(await flatIsGone(), frameRate: FrameRate.max);
    final differs = <String>[];
    for (final part in Cases.now.of(file.markers, short: 12)) {
      for (final share in const [0.0, 0.37, 0.8]) {
        final frame = part.durationFrames * share;
        parts
          ..goTo(part: part.name, frame: frame, since: LottieParts.easesFor)
          ..settle();
        told.setProgress((part.startFrame + frame) / file.durationFrames);
        final ours = await look((canvas) => parts.draw(canvas, size));
        final theirs = await look(
          (canvas) =>
              told.draw(canvas, Offset.zero & size, fit: BoxFit.contain),
        );
        // Moving a kept line rounds its sharp corners a bit differently.
        final apart = [
          for (var i = 0; i < ours.length; i += 4)
            if ([
              for (var part = i; part < i + 4; part++)
                (ours[part] - theirs[part]).abs(),
            ].any((by) => by > 24))
              i,
        ].length;
        if (apart > 8) differs.add("${part.name} at $share: $apart pixels");
      }
    }
    expect(differs, isEmpty);
  });

  test("a frame only moves what was drawn before", () {
    final parts = LottieParts(file);
    final idle = TypewriterAct.idle.name;
    void drawAt(double frame, Canvas canvas) {
      parts
        ..goTo(part: "$idle on", frame: frame, since: LottieParts.easesFor)
        ..draw(canvas, size);
    }

    drawAt(0, Canvas(PictureRecorder()));
    final canvas = _Counts();
    drawAt(1, canvas);
    expect(canvas.pictures, isPositive);
    expect(canvas.shapes, 0);
  });
}

/// Counts what is drawn anew and what is only shown again.
class _Counts implements Canvas {
  int pictures = 0;
  int shapes = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = invocation.memberName;
    if (name == #drawPicture) pictures++;
    if (name == #drawPath || name == #drawRect) shapes++;
  }
}
