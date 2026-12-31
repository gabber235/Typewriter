import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Finds what is really painted, for what no widget can tell.
extension PaintedInk on WidgetTester {
  /// The box around every pixel of [ink] that the window shows [within] a part
  /// of it.
  Future<Rect> inkOf(Color ink, {Rect? within}) async {
    final window = Offset.zero & view.physicalSize / view.devicePixelRatio;
    final part = within?.intersect(window) ?? window;
    final seen = Rect.fromLTRB(
      part.left.floorToDouble(),
      part.top.floorToDouble(),
      part.right.ceilToDouble(),
      part.bottom.ceilToDouble(),
    );
    final layer = binding.renderViews.first.debugLayer! as OffsetLayer;
    final bytes = await runAsync(() async {
      final image = await layer.toImage(seen);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!;
    });
    final width = seen.width.toInt();
    final (red, green, blue) = (ink.r * 255, ink.g * 255, ink.b * 255);
    Rect? found;
    for (var at = 0; at < bytes!.lengthInBytes; at += 4) {
      final away =
          (bytes.getUint8(at) - red).abs() +
          (bytes.getUint8(at + 1) - green).abs() +
          (bytes.getUint8(at + 2) - blue).abs();
      if (away > 12) continue;
      final (x, y) = (at ~/ 4 % width, at ~/ 4 ~/ width);
      final pixel =
          seen.topLeft + Offset(x.toDouble(), y.toDouble()) & const Size(1, 1);
      found = found?.expandToInclude(pixel) ?? pixel;
    }
    if (found == null) fail("Nothing in $seen is painted in $ink");
    return found;
  }
}
