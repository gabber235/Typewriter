import "dart:io";

import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/features/auth/presentation/story/story.dart";

/// Every picture of the stories is drawn by our own code. One that comes from
/// elsewhere asks for its maker and license, so none may slip in.
void main() {
  testWidgets("the pictures of the stories come from no file", (tester) async {
    final asked = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler("flutter/assets", (message) async {
      asked.add(String.fromCharCodes(message!.buffer.asUint8List()));
      return null;
    });
    addTearDown(() => messenger.setMockMessageHandler("flutter/assets", null));
    final pixels = (await tester.runAsync(Pixels.painted))!;
    addTearDown(pixels.dispose);
    expect(asked, isEmpty);
    expect(pixels.names, isNotEmpty);
  });

  test("no texture of a pack ships with the panel or with Widgetbook", () {
    for (final pubspec in ["pubspec.yaml", "widgetbook/pubspec.yaml"]) {
      expect(File(pubspec).readAsStringSync(), isNot(contains("texture")));
    }
    final textures = Directory("assets")
        .listSync(recursive: true)
        .map((file) => file.path)
        .where((path) => path.contains("texture"));
    expect(textures, isEmpty);
  });

  testWidgets("whoever has a face has eyes of their own", (tester) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    addTearDown(pixels.dispose);
    const front = " front";
    final faces = [
      for (final name in pixels.names)
        if (name.endsWith(front) &&
            !name.endsWith("body front") &&
            name != "mask front")
          name.substring(0, name.length - front.length),
    ];
    expect(faces, hasLength(9));
    for (final name in faces) {
      expect(pixels.maybe("$name iris"), isNotNull, reason: name);
    }
  });
}
