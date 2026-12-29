import "dart:io";
import "dart:typed_data";
import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";

/// Shipping a picture asks for its place in the file, its maker and its license,
/// so none may be added or changed without packing them again.
void main() {
  testWidgets("the packed file has every picture of the pack as it is", (
    tester,
  ) async {
    final places = {
      for (final match
          in RegExp(r'"(\w+)": \((\d+), (\d+), (\d+), (\d+)\)').allMatches(
            File(
              "lib/features/auth/presentation/story/world/picture_places.dart",
            ).readAsStringSync(),
          ))
        match[1]!: [for (var i = 2; i < 6; i++) int.parse(match[i]!)],
    };
    final files = {
      for (final file in Directory(
        "tools/story_textures",
      ).listSync(recursive: true))
        if (file is File && file.path.endsWith(".png"))
          file.uri.pathSegments.last.split(".").first: file,
    };
    expect(places.keys, unorderedEquals(files.keys));
    await tester.runAsync(() async {
      final (:wide, high: _, :bytes) = await _read(
        File("assets/story_textures/pictures.png"),
      );
      for (final MapEntry(key: name, value: file) in files.entries) {
        final [left, top, width, height] = places[name]!;
        final own = await _read(file);
        expect((own.wide, own.high), (width, height), reason: name);
        for (var y = 0; y < height; y++) {
          final from = ((top + y) * wide + left) * 4;
          expect(
            Uint8List.sublistView(bytes, from, from + width * 4),
            Uint8List.sublistView(
              own.bytes,
              y * width * 4,
              (y + 1) * width * 4,
            ),
            reason: "row $y of $name",
          );
        }
      }
    });
  });
}

Future<({int wide, int high, Uint8List bytes})> _read(File file) async {
  final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  final bytes = (await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  ))!;
  final (wide, high) = (image.width, image.height);
  image.dispose();
  return (wide: wide, high: high, bytes: Uint8List.sublistView(bytes));
}
