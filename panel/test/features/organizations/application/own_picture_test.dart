import "dart:io";
import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

const _red = Color(0xFFC03020);
const _blue = Color(0xFF2040C0);

PickedFile _file(String name, List<int> begin, {int size = 100}) =>
    PickedFile(name: name, read: () async => Uint8List(size)..setAll(0, begin));

/// A real file, left half red and right half blue.
PickedFile _real(String name) => PickedFile(
  name: name,
  read: () =>
      File("test/features/organizations/application/pictures/$name")
          .readAsBytes(),
);

Matcher _tells(String message) =>
    throwsA(isA<ToldFailure>().having((it) => it.message, "message", message));

/// A small square picture of which each pixel is [color] says.
Uint8List _pixels(Color Function(int x, int y) color, {int side = 24}) =>
    Uint8List.fromList([
      for (var y = 0; y < side; y++)
        for (var x = 0; x < side; x++)
          for (final it in [color(x, y)]) ...[
            (it.r * it.a * 255).round(),
            (it.g * it.a * 255).round(),
            (it.b * it.a * 255).round(),
            (it.a * 255).round(),
          ],
    ]);

Future<Color> _colorAt(ui.Image image, int x, int y) async {
  final bytes = (await image.toByteData())!;
  final at = (y * image.width + x) * 4;
  return Color.fromARGB(
    bytes.getUint8(at + 3),
    bytes.getUint8(at),
    bytes.getUint8(at + 1),
    bytes.getUint8(at + 2),
  );
}

Matcher _about(Color color) => isA<Color>()
    .having((it) => it.r, "red", closeTo(color.r, 0.05))
    .having((it) => it.g, "green", closeTo(color.g, 0.05))
    .having((it) => it.b, "blue", closeTo(color.b, 0.05));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final name in [
    "two.png",
    "two.jpg",
    "two.webp",
    "two.bmp",
    "moving.gif",
    "moving.webp",
  ]) {
    test("$name is read, and a moving one by its first moment", () async {
      final picture = await readPicture(_real(name));
      addTearDown(picture.dispose);

      expect(picture.size, const Size(64, 32));
      expect(await _colorAt(picture.image, 4, 16), _about(_red));
      expect(await _colorAt(picture.image, 60, 16), _about(_blue));
    });
  }

  test(
    "an AVIF is read, or a person hears that it cannot be read here",
    () async {
      try {
        final picture = await readPicture(_real("two.avif"));
        addTearDown(picture.dispose);
        expect(await _colorAt(picture.image, 4, 16), _about(_red));
      } on ToldFailure catch (failure) {
        expect(Platform.isMacOS, isFalse, reason: "macOS reads it");
        expect(
          failure.message,
          "AVIF pictures cannot be read here. Save it as a PNG or JPG first.",
        );
      }
    },
  );

  test(
    "another kind of file is refused by its name",
    () => expectLater(
      readPicture(_file("notes.png", ascii.encode("Hello"))),
      _tells(
        "notes.png is not a picture we can read. Use a PNG, JPG, WebP or GIF.",
      ),
    ),
  );

  test(
    "a file that is too large is refused with its size",
    () => expectLater(
      readPicture(_file("wall.png", _png, size: 28200000)),
      _tells("This picture is 28 MB. Choose one of 20 MB or less."),
    ),
  );

  test(
    "a damaged picture says so",
    () => expectLater(
      readPicture(_file("logo.png", _png)),
      _tells("logo.png is damaged. Choose another picture."),
    ),
  );

  test(
    "a long picture zoomed out is stored whole, on its own ground",
    () async {
      final picture = await readPicture(_real("two.png"));
      addTearDown(picture.dispose);
      final whole = PictureFit(zoom: PictureFit.wholeOf(picture.size));

      final stored = await readPicture(
        PickedFile(name: "cut", read: () => cutPicture(picture, whole)),
      );
      addTearDown(stored.dispose);

      expect(stored.size, const Size(512, 512));
      expect(await _colorAt(stored.image, 10, 256), _about(_red));
      expect(await _colorAt(stored.image, 500, 256), _about(_blue));
      expect(await _colorAt(stored.image, 256, 20), _about(picture.ground));
    },
  );

  group("the ground of a picture", () {
    test("goes on in the color of its edge", () {
      expect(
        groundFor(_pixels((x, y) => x > 5 && x < 18 ? _red : _blue)),
        _blue,
      );
    });

    test("is pale below a dark logo without a background, and deep below a "
        "light one", () {
      Color logo(int x, int y, Color ink) =>
          x > 5 && x < 18 && y > 5 && y < 18 ? ink : const Color(0x00000000);

      final pale = groundFor(
        _pixels((x, y) => logo(x, y, const Color(0xFF101820))),
      );
      final deep = groundFor(
        _pixels((x, y) => logo(x, y, const Color(0xFFFFF4D0))),
      );

      expect(pale.computeLuminance(), greaterThan(0.8));
      expect(deep.computeLuminance(), lessThan(0.06));
      expect((pale.a, deep.a), (1, 1));
    });
  });

  group("the square that shows", () {
    const wide = Size(200, 100);

    test("is the middle of the picture at first", () {
      expect(
        const PictureFit().squareOf(wide),
        const Rect.fromLTWH(50, 0, 100, 100),
      );
    });

    test("follows the hand and stops at the edge of the picture", () {
      final moved = const PictureFit().moved(const Offset(0.2, 0.5), wide);
      expect(moved.squareOf(wide), const Rect.fromLTWH(30, 0, 100, 100));

      final far = moved.moved(const Offset(9, 0), wide);
      expect(far.squareOf(wide), const Rect.fromLTWH(0, 0, 100, 100));
    });

    test("holds the whole picture when a person goes far enough back", () {
      final whole = const PictureFit()
          .zoomed(PictureFit.wholeOf(wide), wide)
          .squareOf(wide);

      expect(whole, const Rect.fromLTWH(0, -50, 200, 200));
    });

    test("keeps a smaller picture inside of it", () {
      final small = const PictureFit()
          .zoomed(0.4, wide)
          .moved(const Offset(9, 9), wide)
          .squareOf(wide);

      expect(small.right, moreOrLessEquals(200));
      expect(small.bottom, moreOrLessEquals(100));
      expect(small.width, moreOrLessEquals(250));
    });

    test("shows no empty edge when it comes close again", () {
      final close = const PictureFit()
          .zoomed(0.4, wide)
          .moved(const Offset(9, 9), wide)
          .zoomed(1, wide);

      final square = close.squareOf(wide);
      expect((square.top, square.bottom), (0, 100));
      expect(square.left, greaterThanOrEqualTo(0));
      expect(square.right, lessThanOrEqualTo(200));
    });
  });
}
