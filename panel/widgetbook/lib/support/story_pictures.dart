import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// A long wordmark without a background.
PickedFile get wordmarkPicture =>
    _file("wordmark.png", const Size(1200, 300), (canvas, size) {
      final ink = Paint()..color = const Color(0xFFE4572E);
      canvas.drawCircle(const Offset(150, 150), 130, ink);
      for (final (index, height) in const [
        220.0,
        150.0,
        190.0,
        150.0,
        240.0,
        150.0,
      ].indexed) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            330 + index * 145,
            280 - height,
            440 + index * 145,
            280,
            const Radius.circular(28),
          ),
          ink,
        );
      }
    });

/// A high painting that reaches its edges.
PickedFile get landscapePicture =>
    _file("landscape.png", const Size(720, 1080), (canvas, size) {
      final sky = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [
        const Color(0xFF27476E),
        const Color(0xFFF2A65A),
      ]);
      canvas
        ..drawRect(Offset.zero & size, Paint()..shader = sky)
        ..drawCircle(
          const Offset(480, 430),
          110,
          Paint()..color = const Color(0xFFFFE8B6),
        );
      for (final (index, color) in const [
        Color(0xFF6B5B95),
        Color(0xFF3F4B7F),
        Color(0xFF1C2541),
      ].indexed) {
        final top = 620.0 + index * 130;
        canvas.drawPath(
          Path()
            ..moveTo(0, top + 90)
            ..lineTo(180 + index * 90, top - 60)
            ..lineTo(400 + index * 40, top + 70)
            ..lineTo(600 - index * 60, top - 20)
            ..lineTo(size.width, top + 60)
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height)
            ..close(),
          Paint()..color = color,
        );
      }
    });

/// Not a picture at all.
PickedFile get notesFile => PickedFile(
  name: "notes.txt",
  read: () async => utf8.encode("Buy more ribbon"),
);

/// Draws a picture on the spot.
PickedFile _file(
  String name,
  Size size,
  void Function(Canvas canvas, Size size) draw,
) => PickedFile(
  name: name,
  read: () async {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder), size);
    final drawing = recorder.endRecording();
    final image = await drawing.toImage(
      size.width.round(),
      size.height.round(),
    );
    drawing.dispose();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return png!.buffer.asUint8List();
  },
);
