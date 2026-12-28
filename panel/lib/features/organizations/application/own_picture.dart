import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

part "own_picture.freezed.dart";
part "own_picture.g.dart";

/// Where a person gets a picture of their own, and where it goes.
abstract interface class OwnPictures {
  /// Lets the person choose a file, or gives null when they chose none.
  Future<PickedFile?> choose();

  /// Stores [png] and gives the address everybody can load it from.
  Future<String> store(Uint8List png);
}

/// The one switch of own pictures: without a place to store them nobody is
/// offered to choose one.
// TODO: Give the real one once the backend can store files.
@riverpod
OwnPictures? ownPictures(Ref ref) => null;

/// The most a picture file may weigh. The panel only reads it, and never sends
/// more than the small square it cuts out.
const _largestFile = 20 * 1000 * 1000;

/// The longest side of a picture in memory. Any more is never seen in a logo.
const _longestSide = 2048;

/// The kinds of picture a person can use, told apart by how a file begins,
/// since its name can say anything.
enum PictureKind {
  png("PNG"),
  jpg("JPG"),
  webp("WebP"),
  gif("GIF"),
  bmp("BMP"),

  /// Not every computer and browser can read it.
  avif("AVIF");

  const PictureKind(this.label);

  final String label;

  static PictureKind? of(Uint8List bytes) {
    bool has(List<int> mark, {int at = 0}) =>
        bytes.length >= at + mark.length &&
        mark.indexed.every((it) => bytes[at + it.$1] == it.$2);
    bool says(String mark, {int at = 0}) => has(ascii.encode(mark), at: at);
    if (has(const [0x89, 0x50, 0x4E, 0x47])) return png;
    if (has(const [0xFF, 0xD8, 0xFF])) return jpg;
    if (says("RIFF") && says("WEBP", at: 8)) return webp;
    if (says("GIF8")) return gif;
    if (says("BM")) return bmp;
    if (says("ftypavif", at: 4) || says("ftypavis", at: 4)) return avif;
    return null;
  }
}

/// Reads the picture in [file], or throws a [ToldFailure] that says what is
/// wrong with it. Of a moving picture it takes the first moment. Whoever asked
/// disposes it.
Future<OwnPicture> readPicture(PickedFile file) async {
  final bytes = await file.read();
  if (bytes.length > _largestFile) {
    final size = (bytes.length / 1000000).toStringAsFixed(0);
    throw ToldFailure("This picture is $size MB. Choose one of 20 MB or less.");
  }
  final kind = PictureKind.of(bytes);
  if (kind == null) {
    throw ToldFailure(
      "${file.name} is not a picture we can read. Use a PNG, JPG, WebP or GIF.",
    );
  }
  final ui.Image image;
  try {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        final longest = max(width, height);
        if (longest <= _longestSide) return const ui.TargetImageSize();
        // The other side follows by itself.
        return width == longest
            ? const ui.TargetImageSize(width: _longestSide)
            : const ui.TargetImageSize(height: _longestSide);
      },
    );
    image = (await codec.getNextFrame()).image;
    codec.dispose();
  } on Object {
    throw ToldFailure(
      kind == PictureKind.avif
          ? "AVIF pictures cannot be read here. Save it as a PNG or JPG first."
          : "${file.name} is damaged. Choose another picture.",
    );
  }
  return OwnPicture.of(image);
}

/// A picture of a person that is ready to be placed in the square of a logo.
@immutable
final class OwnPicture {
  const OwnPicture._(
    this.image, {
    required this.ground,
    required this.color,
    required this.cutOut,
  });

  static Future<OwnPicture> of(ui.Image image) async {
    final pixels = await samplePicture(image);
    return OwnPicture._(
      image,
      ground: groundFor(pixels),
      color: standoutColor(pixels),
      cutOut: _isCutOut(pixels),
    );
  }

  final ui.Image image;

  /// What fills the square wherever the picture does not. It is part of the
  /// logo, so that looks the same in light and dark.
  final Color ground;

  /// The color that stands out in it, if it has any.
  final Color? color;

  /// Whether it has no background of its own.
  final bool cutOut;

  Size get size => Size(image.width.toDouble(), image.height.toDouble());

  /// How it lies in the square at first. A logo without a background, or one
  /// much longer than it is high, shows whole. Any other picture fills it.
  PictureFit get firstFit {
    final long = size.longestSide / size.shortestSide > 2.2;
    if (!cutOut && !long) return const PictureFit();
    return PictureFit(zoom: PictureFit.wholeOf(size) * (cutOut ? 0.84 : 1));
  }

  /// Draws the logo that [fit] makes of it into [square].
  void paint(Canvas canvas, Rect square, PictureFit fit) {
    final shown = fit.squareOf(size);
    final scale = square.width / shown.width;
    canvas
      ..save()
      ..clipRect(square)
      ..drawRect(square, Paint()..color = ground)
      ..drawImageRect(
        image,
        Offset.zero & size,
        (square.topLeft - shown.topLeft * scale) & (size * scale),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
  }

  /// The same picture for somebody else, who disposes it too.
  OwnPicture clone() =>
      OwnPicture._(image.clone(), ground: ground, color: color, cutOut: cutOut);

  void dispose() => image.dispose();
}

/// Which square of a picture shows: how close it is, and where its middle lies
/// in shares of the picture.
///
/// At a [zoom] of 1 the picture just fills the square. Closer to 0 it is
/// smaller than that.
@freezed
abstract class PictureFit with _$PictureFit {
  const factory PictureFit({
    @Default(1) double zoom,
    @Default(Offset(0.5, 0.5)) Offset middle,
  }) = _PictureFit;
  const PictureFit._();

  static const closest = 4.0;

  /// Where all of a picture of [size] shows.
  static double wholeOf(Size size) => size.shortestSide / size.longestSide;

  /// The smallest it gets: all of it, with some room around.
  static double farthest(Size size) => wholeOf(size) * 0.6;

  static PictureFit lerp(PictureFit from, PictureFit to, double at) =>
      PictureFit(
        zoom: lerpDouble(from.zoom, to.zoom, at)!,
        middle: Offset.lerp(from.middle, to.middle, at)!,
      );

  /// The square of a picture of [size] that shows. It reaches past the picture
  /// where that is smaller.
  Rect squareOf(Size size) {
    final side = size.shortestSide / zoom;
    return Rect.fromCenter(
      center: Offset(middle.dx * size.width, middle.dy * size.height),
      width: side,
      height: side,
    );
  }

  /// Moves a picture of [size] by [shift], in shares of the square a person
  /// sees. It fills that square where it is larger, and stays inside of it
  /// where it is smaller.
  PictureFit moved(Offset shift, Size size) {
    final side = size.shortestSide / zoom;
    return copyWith(
      middle:
          middle -
          Offset(shift.dx * side / size.width, shift.dy * side / size.height),
    )._within(size);
  }

  PictureFit zoomed(double zoom, Size size) =>
      copyWith(zoom: clampDouble(zoom, farthest(size), closest))._within(size);

  PictureFit _within(Size size) {
    final side = size.shortestSide / zoom;
    double kept(double at, double length) {
      final edge = side / 2 / length;
      return clampDouble(at, min(edge, 1 - edge), max(edge, 1 - edge));
    }

    return copyWith(
      middle: Offset(kept(middle.dx, size.width), kept(middle.dy, size.height)),
    );
  }
}

/// How many pixels a stored picture is wide and high.
const _storedSide = 512;

/// The logo that [fit] makes of [picture], as the PNG that is stored.
Future<Uint8List> cutPicture(OwnPicture picture, PictureFit fit) async {
  final recorder = ui.PictureRecorder();
  picture.paint(
    Canvas(recorder),
    Offset.zero & Size.square(_storedSide.toDouble()),
    fit,
  );
  final drawing = recorder.endRecording();
  final square = await drawing.toImage(_storedSide, _storedSide);
  drawing.dispose();
  final png = await square.toByteData(format: ui.ImageByteFormat.png);
  square.dispose();
  return png!.buffer.asUint8List();
}

/// The pixels along the edge of a small square picture in [rgba].
Iterable<int> _edgeOf(Uint8List rgba) sync* {
  final side = sqrt(rgba.length ~/ 4).round();
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final inside = x > 0 && y > 0 && x < side - 1 && y < side - 1;
      if (!inside) yield (y * side + x) * 4;
    }
  }
}

/// Whether most of the edge of a small square picture in [rgba] is see through.
bool _isCutOut(Uint8List rgba) {
  final edge = _edgeOf(rgba).toList();
  return edge.where((at) => rgba[at + 3] < 230).length > edge.length / 4;
}

/// What a small square picture in [rgba] lies on where it does not reach.
///
/// A picture with a background goes on in the color of its edge, so nobody sees
/// where it ends. One without lies on a pale or a deep tone of its own color,
/// whichever it can be seen on.
Color groundFor(Uint8List rgba) {
  if (!_isCutOut(rgba)) {
    final edge = _edgeOf(rgba).where((at) => rgba[at + 3] >= 230).toList();
    // The middle one of them, which a few odd pixels do not change.
    int middle(int channel) =>
        (edge.map((at) => rgba[at + channel]).toList()
          ..sort())[edge.length ~/ 2];
    return Color.fromARGB(255, middle(0), middle(1), middle(2));
  }
  var light = 0.0;
  var there = 0.0;
  for (var at = 0; at + 3 < rgba.length; at += 4) {
    final alpha = rgba[at + 3] / 255;
    there += alpha;
    // The channels already are as weak as the pixel is see through.
    light +=
        Color.fromARGB(
          255,
          rgba[at],
          rgba[at + 1],
          rgba[at + 2],
        ).computeLuminance() *
        (alpha < 0.05 ? 0 : 1);
  }
  final color = standoutColor(rgba);
  final hct = Hct.fromInt((color ?? const Color(0xFF808080)).toARGB32());
  final colorful = hct.chroma > 8;
  final deep = there > 0 && light / there > 0.4;
  return Color(
    Hct.from(hct.hue, colorful ? (deep ? 18 : 10) : 0, deep ? 18 : 95).toInt(),
  );
}
