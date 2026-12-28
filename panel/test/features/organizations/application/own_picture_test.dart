import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

PictureFile _file(String name, List<int> begin, {int size = 100}) =>
    PictureFile(name: name, bytes: Uint8List(size)..setAll(0, begin));

void main() {
  test("a file that begins like a picture can be tried, whatever its name", () {
    expect(pictureProblem(_file("logo.txt", _png)), isNull);
    expect(pictureProblem(_file("logo", const [0xFF, 0xD8, 0xFF])), isNull);
    expect(pictureProblem(_file("logo", ascii.encode("RIFF1234WEBP"))), isNull);
  });

  test("another kind of file is refused by its name", () {
    expect(
      pictureProblem(_file("notes.png", ascii.encode("Hello"))),
      "notes.png is not a picture we can read. Use a PNG, JPG or WebP.",
    );
  });

  test("a picture that is too large is refused with its size", () {
    expect(
      pictureProblem(_file("wall.png", _png, size: 8200000)),
      "This picture is 8.2 MB. Choose one of 5 MB or less.",
    );
  });

  test("a damaged picture says so", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await expectLater(
      readPicture(_file("logo.png", _png)),
      throwsA(
        isA<ToldFailure>().having(
          (it) => it.message,
          "message",
          "logo.png is damaged. Choose another picture.",
        ),
      ),
    );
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

    test("never leaves the picture when it goes back from close by", () {
      final corner = const PictureFit()
          .zoomed(4, wide)
          .moved(const Offset(-99, -99), wide);
      expect(corner.squareOf(wide).bottomRight, const Offset(200, 100));

      expect(
        corner.zoomed(0.1, wide).squareOf(wide),
        const Rect.fromLTWH(100, 0, 100, 100),
      );
    });
  });
}
