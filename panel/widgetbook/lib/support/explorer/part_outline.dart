import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/support/explorer/catalog_stage.dart";

/// Draws a ring around the part that was [opened], for long enough to find it
/// in the panel below.
class PartOutline extends HookWidget {
  const PartOutline(this.opened, {super.key});

  final ValueListenable<OpenedPart?> opened;

  static const _stays = Duration(milliseconds: 1600);

  @override
  Widget build(BuildContext context) {
    final opened = useValueListenable(this.opened);
    final time = useAnimationController(
      duration: _stays,
      // It tells where to look, so it is there just as long without motion.
      animationBehavior: AnimationBehavior.preserve,
    );
    useEffect(() {
      opened?.at == null ? time.reset() : unawaited(time.forward(from: 0));
      return null;
    }, [opened]);
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _Ring(
          opened,
          time,
          over: context,
          color: context.colors.focusRing,
          radius: context.shapes.medium,
          still: MediaQuery.disableAnimationsOf(context),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(
    this.opened,
    this.time, {
    required this.over,
    required this.color,
    required this.radius,
    required this.still,
  }) : super(repaint: time);

  final OpenedPart? opened;
  final Animation<double> time;
  final BuildContext over;
  final Color color;
  final double radius;
  final bool still;

  static const _room = 4.0;
  static const _width = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (time.value == 0 || time.value == 1) return;
    final place = _place;
    if (place == null) return;
    final shown = still
        ? 1.0
        : const Interval(0, 0.12, curve: Curves.easeOut).transform(time.value) *
              (1 -
                  const Interval(
                    0.7,
                    1,
                    curve: Curves.easeIn,
                  ).transform(time.value));
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width
      ..color = color.withValues(alpha: color.a * shown);
    if (_shape case final shape?) {
      // Only the half outside the card, so its own edge stays as it is.
      final page = Path()..addRect(Offset.zero & size);
      canvas
        ..save()
        ..clipRect(place.inflate(_width * 2))
        ..clipPath(Path.combine(PathOperation.difference, page, shape))
        ..drawPath(shape, ink..strokeWidth = _width * 2)
        ..restore();
      return;
    }
    final seen = place
        .inflate(_room)
        .intersect((Offset.zero & size).deflate(_width));
    if (seen.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(seen, Radius.circular(radius)),
      ink,
    );
  }

  /// Its own shape where it is now, for something that has one.
  Path? get _shape {
    final own = over.findRenderObject();
    final part = opened?.at;
    final outline = opened?.outline;
    if (own is! RenderBox || part == null || outline == null) return null;
    final onto = Matrix4.inverted(own.getTransformTo(null))
      ..multiply(part.getTransformTo(null));
    return outline
        .getOuterPath(Offset.zero & part.size)
        .transform(onto.storage);
  }

  /// Where it is now. The page below may still move or scroll.
  Rect? get _place {
    final own = over.findRenderObject();
    final part = opened?.at;
    if (own is! RenderBox || part == null) return null;
    if (!part.attached || !part.hasSize) return null;
    Rect on(RenderBox box) => MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final list = opened?.within;
    final whole = on(part);
    final seen = list != null && list.attached && list.hasSize
        ? whole.intersect(on(list))
        : whole;
    if (seen.isEmpty) return null;
    return Rect.fromPoints(
      own.globalToLocal(seen.topLeft),
      own.globalToLocal(seen.bottomRight),
    );
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.opened != opened || old.color != color || old.still != still;
}
