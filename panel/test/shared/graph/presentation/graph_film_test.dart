import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _white = Color(0xffffffff);

/// What [color] looks like through [filter].
Future<Color> _through(ColorFilter filter, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..saveLayer(null, Paint()..colorFilter = filter)
    ..drawColor(color, BlendMode.src)
    ..restore();
  final image = await recorder.endRecording().toImage(1, 1);
  final bytes = (await image.toByteData())!;
  return Color.fromARGB(
    bytes.getUint8(3),
    bytes.getUint8(0),
    bytes.getUint8(1),
    bytes.getUint8(2),
  );
}

double _contrast(Color one, Color other) {
  final a = one.computeLuminance() + 0.05;
  final b = other.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

void main() {
  /// Any color an extension can give to what it draws.
  final accents = [
    for (var hue = 0.0; hue < 360; hue += 30)
      for (final lightness in [0.35, 0.5, 0.65])
        HSLColor.fromAHSL(1, hue, 0.8, lightness).toColor(),
  ];

  for (final dark in [false, true]) {
    final mode = dark ? "dark" : "light";

    test("in a $mode panel, words of any color of card are read on the film "
        "where the trail came", () async {
      for (final glow in const [
        GraphGlow(fresh: 0.3),
        GraphGlow(fresh: 1),
        GraphGlow(steady: 1),
        GraphGlow(steady: 1, fresh: 1),
      ]) {
        final (ground, ink) = GraphFilm.of(glow);
        for (final accent in accents) {
          final painted = accent.behindWhite(dark: dark);
          final film = GraphFilm.filter(ground, ink, 1, card: painted);
          final words = await _through(film, _white);
          final card = await _through(film, painted);
          expect(_contrast(card, words), greaterThan(4.5), reason: "$accent");
        }
      }
    });

    test("in a $mode panel, any color of card is lighter where something "
        "happened, and most where it lasts", () async {
      Future<List<double>> depths(GraphGlow? glow) async {
        final (ground, ink) = GraphFilm.of(glow);
        return [
          for (final accent in accents)
            if (accent.behindWhite(dark: dark) case final painted)
              (await _through(
                GraphFilm.filter(ground, ink, 1, card: painted),
                painted,
              )).computeLuminance(),
        ];
      }

      final quiet = await depths(null);
      final happened = await depths(const GraphGlow(fresh: 0.3));
      final lasts = await depths(const GraphGlow(steady: 1));
      expect(happened.min, greaterThan(quiet.max));
      expect(lasts.min, greaterThan(happened.max));
    });
  }

  test("words on a sheet or an area are read on the film, whatever their own "
      "colors", () async {
    for (final (ground, ink) in const [
      // Dark words on light paper, and light words on dark paper.
      (Color(0xfff1ead2), Color(0xff20242b)),
      (Color(0xff2b2a22), Color(0xffe8ecf2)),
      // Words on a faint wash that is as deep as they are.
      (Color(0x214caf50), Color(0xff4c9f50)),
    ]) {
      final film = GraphFilm.words(ground, ink, 1);
      final paper = Color.alphaBlend(
        (await _through(
          film,
          ground.withValues(alpha: 1),
        )).withValues(alpha: ground.a),
        FilmColors.plate,
      );
      expect(_contrast(await _through(film, ink), paper), greaterThan(4.5));
    }
  });

  test("without any film a color is itself", () async {
    const color = Color(0xffc62828);
    final (ground, ink) = GraphFilm.of(null);
    expect(await _through(GraphFilm.filter(ground, ink, 0), color), color);
  });
}
