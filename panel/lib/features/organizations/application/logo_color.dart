import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

part "logo_color.g.dart";

/// The picture of an organization at [url], which may hold the picture itself.
///
/// One a person uploaded is stored at two sizes. The small one comes unless
/// more [pixels] than it has are to be filled.
ImageProvider organizationPicture(String url, {double pixels = 0}) {
  final held = Uri.tryParse(url)?.data;
  if (held != null) return MemoryImage(held.contentAsBytes());
  const large = "/512.webp";
  return NetworkImage(
    pixels <= 256 && url.endsWith(large)
        ? "${url.substring(0, url.length - large.length)}/256.webp"
        : url,
  );
}

/// The color that stands out in the picture at [url], or null when the picture
/// has none to read or never came.
///
/// It reads the picture the logo already shows, out of the same cache, so it
/// asks for nothing itself. A color stays known for the whole visit. One that
/// failed is read again the next time a logo asks.
@riverpod
Future<Color?> logoColor(Ref ref, String url) async {
  if (url.isEmpty) return null;
  final known = ref.keepAlive();
  final color = await _read(organizationPicture(url));
  if (color == null) known.close();
  return color;
}

/// Small enough to read at once, and it mixes away single odd pixels.
const _side = 24;

Future<Color?> _read(ImageProvider picture) {
  final read = Completer<Color?>();
  final stream = picture.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void done(FutureOr<Color?> color) {
    if (!read.isCompleted) read.complete(color);
    stream.removeListener(listener);
  }

  listener = ImageStreamListener(
    (info, _) => done(
      samplePicture(info.image).then(standoutColor).whenComplete(info.dispose),
    ),
    // The logo itself tells that its picture did not come.
    onError: (_, _) => done(null),
  );
  stream.addListener(listener);
  return read.future;
}

/// The pixels of [picture] made so small that they are read at once.
Future<Uint8List> samplePicture(ui.Image picture) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    picture,
    Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
    const Rect.fromLTWH(0, 0, _side * 1.0, _side * 1.0),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final drawing = recorder.endRecording();
  final small = await drawing.toImage(_side, _side);
  drawing.dispose();
  final pixels = await small.toByteData();
  small.dispose();
  return pixels!.buffer.asUint8List();
}

/// The color a person would name when asked what color a picture of these
/// [rgba] pixels has.
///
/// The hue with the most vivid pixels wins, however much black, white or gray
/// lies around it. A picture without any hue gives the middle of its grays.
Color? standoutColor(Uint8List rgba) {
  const hues = 18;
  final found = List.generate(hues, (_) => _Mix());
  final all = _Mix();
  for (var at = 0; at + 3 < rgba.length; at += 4) {
    final there = rgba[at + 3] / 255;
    if (there < 0.5) continue;
    final color = Color.fromARGB(255, rgba[at], rgba[at + 1], rgba[at + 2]);
    final hsv = HSVColor.fromColor(color);
    all.add(color, there);
    final vivid = hsv.saturation * hsv.value;
    if (vivid < 0.15) continue;
    found[(hsv.hue / 360 * hues).floor() % hues].add(color, vivid * there);
  }
  if (all.weight == 0) return null;
  final most = found.reduce((a, b) => a.weight >= b.weight ? a : b);
  return most.weight < all.weight * 0.03 ? all.color.gray : most.color;
}

class _Mix {
  double weight = 0;
  double _red = 0;
  double _green = 0;
  double _blue = 0;

  void add(Color color, double share) {
    weight += share;
    _red += color.r * share;
    _green += color.g * share;
    _blue += color.b * share;
  }

  Color get color => Color.from(
    alpha: 1,
    red: _red / weight,
    green: _green / weight,
    blue: _blue / weight,
  );
}

extension on Color {
  Color get gray {
    final hct = Hct.fromInt(toARGB32());
    return Color(Hct.from(hct.hue, 0, hct.tone).toInt());
  }
}

/// The color [identity] has without a picture. It is always the same one.
Color colorOfIdentity(String identity) => Color(
  Hct.from((steadyNumberOf(identity) % 360).toDouble(), 36, 48).toInt(),
);

/// A number that belongs to [text], the same on every machine and every day.
int steadyNumberOf(String text) =>
    text.codeUnits.fold(7, (number, unit) => (number * 31 + unit) & 0x3fffffff);

/// This color as a flat area on a card, dark enough on a light one and light
/// enough on a dark one to be seen, whatever logo it came from.
extension LogoBand on Color {
  Color bandIn(Brightness brightness) {
    final hct = Hct.fromInt(toARGB32());
    final (low, high) = switch (brightness) {
      Brightness.light => (28.0, 62.0),
      Brightness.dark => (36.0, 62.0),
    };
    return Color(
      Hct.from(
        hct.hue,
        min(hct.chroma, 64),
        clampDouble(hct.tone, low, high),
      ).toInt(),
    );
  }
}
