import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

part "own_picture.freezed.dart";
part "own_picture.g.dart";

/// Where a person gets a picture of their own, and where it goes.
abstract interface class OwnPictures {
  /// Lets the person choose a file, or gives null when they chose none.
  Future<PictureFile?> choose();

  /// Stores [png] and gives the address everybody can load it from.
  Future<String> store(Uint8List png);
}

/// The one switch of own pictures: without a place to store them nobody is
/// offered to choose one.
// TODO: Give the real one once the backend can store files.
@riverpod
OwnPictures? ownPictures(Ref ref) => null;

/// A file a person chose from their computer.
@freezed
abstract class PictureFile with _$PictureFile {
  const factory PictureFile({required String name, required Uint8List bytes}) =
      _PictureFile;
}

/// The most a picture file may weigh.
const largestPictureFile = 5 * 1000 * 1000;

/// Why a picture of [file] cannot be used, or null when it can be tried.
String? pictureProblem(PictureFile file) {
  if (!_isPicture(file.bytes)) {
    return "${file.name} is not a picture we can read. Use a PNG, JPG or WebP.";
  }
  if (file.bytes.length > largestPictureFile) {
    final size = (file.bytes.length / 1000000).toStringAsFixed(1);
    return "This picture is $size MB. Choose one of 5 MB or less.";
  }
  return null;
}

/// Looks at how the file begins, since a name can say anything.
bool _isPicture(Uint8List bytes) {
  bool has(List<int> mark, {int at = 0}) =>
      bytes.length >= at + mark.length &&
      mark.indexed.every((it) => bytes[at + it.$1] == it.$2);
  return has(const [0x89, 0x50, 0x4E, 0x47]) ||
      has(const [0xFF, 0xD8, 0xFF]) ||
      (has(ascii.encode("RIFF")) && has(ascii.encode("WEBP"), at: 8));
}

/// Reads the picture in [file], or throws a [ToldFailure] that says what is
/// wrong with it. Whoever asked disposes it.
Future<ui.Image> readPicture(PictureFile file) async {
  if (pictureProblem(file) case final problem?) throw ToldFailure(problem);
  try {
    final codec = await ui.instantiateImageCodec(file.bytes);
    final picture = (await codec.getNextFrame()).image;
    codec.dispose();
    return picture;
  } on Object {
    throw ToldFailure("${file.name} is damaged. Choose another picture.");
  }
}

/// Which square of a picture shows: how close it is, and where its middle lies
/// in shares of the picture.
@freezed
abstract class PictureFit with _$PictureFit {
  const factory PictureFit({
    @Default(1) double zoom,
    @Default(Offset(0.5, 0.5)) Offset middle,
  }) = _PictureFit;
  const PictureFit._();

  static const closest = 4.0;

  /// The square of a picture of [size] that shows.
  Rect squareOf(Size size) {
    final side = size.shortestSide / zoom;
    return Rect.fromCenter(
      center: Offset(middle.dx * size.width, middle.dy * size.height),
      width: side,
      height: side,
    );
  }

  /// Moves a picture of [size] by [shift], in shares of the square a person
  /// sees. It always fills that square.
  PictureFit moved(Offset shift, Size size) {
    final side = size.shortestSide / zoom;
    return copyWith(
      middle:
          middle -
          Offset(shift.dx * side / size.width, shift.dy * side / size.height),
    )._within(size);
  }

  PictureFit zoomed(double zoom, Size size) =>
      copyWith(zoom: clampDouble(zoom, 1, closest))._within(size);

  PictureFit _within(Size size) {
    final side = size.shortestSide / zoom;
    double kept(double at, double length) =>
        clampDouble(at, side / 2 / length, 1 - side / 2 / length);
    return copyWith(
      middle: Offset(kept(middle.dx, size.width), kept(middle.dy, size.height)),
    );
  }
}

/// How many pixels a stored picture is wide and high.
const _storedSide = 512;

/// The square of [picture] that [fit] shows, as the PNG that is stored.
Future<Uint8List> cutPicture(ui.Image picture, PictureFit fit) async {
  final size = Size(picture.width.toDouble(), picture.height.toDouble());
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    picture,
    fit.squareOf(size),
    Offset.zero & Size.square(_storedSide.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final drawing = recorder.endRecording();
  final square = await drawing.toImage(_storedSide, _storedSide);
  drawing.dispose();
  final png = await square.toByteData(format: ui.ImageByteFormat.png);
  square.dispose();
  return png!.buffer.asUint8List();
}
