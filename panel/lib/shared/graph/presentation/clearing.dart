import "package:typewriter_panel/typewriter_panel.dart";

/// Words that lie on the ground of a [Graph]. The dots fade out around them, so
/// they can be read without a surface of their own.
class Clearing extends StatelessWidget {
  const Clearing({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ClearingPainter(Surface.colorOf(context)),
    child: child,
  );
}

class _ClearingPainter extends CustomPainter {
  const _ClearingPainter(this.ground);

  final Color ground;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      (Offset.zero & size).inflate(11),
      const Radius.circular(14),
    ),
    Paint()
      ..color = ground
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
  );

  @override
  bool shouldRepaint(_ClearingPainter old) => old.ground != ground;
}
