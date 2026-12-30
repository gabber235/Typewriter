import "package:typewriter_panel/typewriter_panel.dart";

/// The dashes around a place that waits for something.
class DashesPainter extends CustomPainter {
  const DashesPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  static const _dash = 6.0;
  static const _space = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          Radius.circular(radius),
        ),
      );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    for (final side in edge.computeMetrics()) {
      // A whole number of dashes, so no two meet where the edge closes.
      final count = (side.length / (_dash + _space)).round();
      final step = side.length / count;
      for (var dash = 0; dash < count; dash++) {
        canvas.drawPath(
          side.extractPath(dash * step, dash * step + _dash),
          line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(DashesPainter old) =>
      old.color != color || old.radius != radius;
}
