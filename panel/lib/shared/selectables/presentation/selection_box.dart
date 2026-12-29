import "package:typewriter_panel/typewriter_panel.dart";

/// The box a person draws with the mouse around what they want to select.
///
/// It lies over what it selects from and only shows [box], in its own pixels.
/// What was drawn last fades when it is let go.
class SelectionBox extends HookWidget {
  const SelectionBox({required this.box, super.key});

  /// Null while a person draws none.
  final Rect? box;

  @override
  Widget build(BuildContext context) {
    final last = useRef<Rect?>(null);
    if (box != null) last.value = box;
    final clock = useAnimationController(
      duration: const Duration(milliseconds: 180),
    );
    final still = MediaQuery.disableAnimationsOf(context);
    useEffect(() {
      box != null || still
          ? clock.value = box == null ? 0 : 1
          : unawaited(clock.reverse());
      return null;
    }, [box == null, still]);
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _BoxPainter(
          box: last.value,
          color: context.colors.selection,
          shows: clock,
        ),
      ),
    );
  }
}

class _BoxPainter extends CustomPainter {
  _BoxPainter({required this.box, required this.color, required this.shows})
    : super(repaint: shows);

  final Rect? box;
  final Color color;
  final Animation<double> shows;

  @override
  void paint(Canvas canvas, Size size) {
    final box = this.box;
    if (box == null || shows.value == 0) return;
    final shape = RRect.fromRectAndRadius(box, const Radius.circular(6));
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRRect(
        shape,
        Paint()..color = color.withValues(alpha: 0.12 * shows.value),
      )
      ..drawRRect(
        shape,
        Paint()
          ..color = color.withValues(alpha: 0.7 * shows.value)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_BoxPainter old) => box != old.box || color != old.color;
}
