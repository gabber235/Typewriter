import "package:typewriter_panel/typewriter_panel.dart";

/// Keeps the shapes behind [child] away from it. They fade out towards it on
/// all sides, so the free place has no edge that anyone can see. It clears up
/// as [child] arrives.
class ClearPatch extends StatelessWidget {
  const ClearPatch({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: Arriving(
          child: CustomPaint(painter: _ClearPainter(Surface.colorOf(context))),
        ),
      ),
      child,
    ],
  );
}

class _ClearPainter extends CustomPainter {
  const _ClearPainter(this.ground);

  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    final short = size.shortestSide;
    final soft = clampDouble(short * 0.2, 8, 56);
    final area = (Offset.zero & size).inflate(soft * 0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(area, Radius.circular(area.shortestSide / 2)),
      Paint()
        ..color = ground
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, soft),
    );
  }

  @override
  bool shouldRepaint(_ClearPainter old) => old.ground != ground;
}
