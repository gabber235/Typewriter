import "package:typewriter_panel/typewriter_panel.dart";

/// The outline of a card, which tells the part it plays in a chain: round
/// where one begins, pointed where one of several ways is chosen.
class ResourceCardShape extends OutlinedBorder {
  const ResourceCardShape(this.flow, {super.side});

  final ResourceFlow flow;

  static const _corner = 10.0;

  Path _path(Rect rect) {
    final half = rect.height / 2;
    final corner = min(_corner, half);
    if (flow == ResourceFlow.begins) {
      final round = Radius.circular(min(half, 25));
      return Path()..addRRect(
        RRect.fromRectAndCorners(
          rect,
          topLeft: round,
          bottomLeft: round,
          topRight: Radius.circular(corner),
          bottomRight: Radius.circular(corner),
        ),
      );
    }
    if (flow == ResourceFlow.chooses) {
      final point = min(14.0, rect.width / 6);
      final right = rect.right - point;
      return Path()
        ..moveTo(rect.left + corner, rect.top)
        ..lineTo(right - 4, rect.top)
        ..quadraticBezierTo(right + 1, rect.top, right + 3, rect.top + 5)
        ..lineTo(rect.right - 1.5, rect.top + half - 3)
        ..quadraticBezierTo(
          rect.right + 0.5,
          rect.top + half,
          rect.right - 1.5,
          rect.top + half + 3,
        )
        ..lineTo(right + 3, rect.bottom - 5)
        ..quadraticBezierTo(right + 1, rect.bottom, right - 4, rect.bottom)
        ..lineTo(rect.left + corner, rect.bottom)
        ..arcToPoint(
          Offset(rect.left, rect.bottom - corner),
          radius: Radius.circular(corner),
        )
        ..lineTo(rect.left, rect.top + corner)
        ..arcToPoint(
          Offset(rect.left + corner, rect.top),
          radius: Radius.circular(corner),
        )
        ..close();
    }
    return Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(corner)));
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(side.strokeInset));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.color.a == 0) return;
    canvas.drawPath(_path(rect.inflate(side.strokeOffset / 2)), side.toPaint());
  }

  @override
  ResourceCardShape copyWith({BorderSide? side}) =>
      ResourceCardShape(flow, side: side ?? this.side);

  @override
  ShapeBorder scale(double t) => ResourceCardShape(flow, side: side.scale(t));

  @override
  bool operator ==(Object other) =>
      other is ResourceCardShape && other.flow == flow && other.side == side;

  @override
  int get hashCode => Object.hash(flow, side);
}
