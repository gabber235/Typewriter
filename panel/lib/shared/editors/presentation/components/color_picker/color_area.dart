import "package:typewriter_panel/typewriter_panel.dart";

/// Picks how strong and how bright a color is, on one area for both.
///
/// The caller owns the color and receives every candidate through [onChanged].
/// The keyboard goes into the area first, as into a text field. Inside, the
/// direction keys move the knob, in bigger steps with Shift and in finer ones
/// with Control, for as long as they are held.
class ColorArea extends StatefulWidget {
  const ColorArea({
    required this.color,
    required this.onChanged,
    this.enabled = true,
    this.autofocus = false,
    super.key,
  });

  final HSVColor color;
  final ValueChanged<HSVColor> onChanged;
  final bool enabled;
  final bool autofocus;

  @override
  State<ColorArea> createState() => _ColorAreaState();
}

class _ColorAreaState extends State<ColorArea> {
  static const _step = 0.02;
  static const _biggerStep = 0.1;
  static const _finerStep = 0.005;

  var _pressedAt = Offset.zero;

  /// Where the knob was put. A dark color keeps only a few of the places the
  /// knob can have, so without this a small step would fall back.
  HSVColor? _put;

  HSVColor get _color {
    final put = _put;
    if (put == null) return widget.color;
    // Gray looks the same in every hue, so the hue around it decides.
    final own = put.saturation * put.value < 0.0001
        ? put.withHue(widget.color.hue)
        : put;
    return own.toColor() == widget.color.toColor() ? own : widget.color;
  }

  void _change({double? saturation, double? value}) {
    if (!widget.enabled) return;
    final from = _color;
    final next = from
        .withSaturation(clampDouble(saturation ?? from.saturation, 0, 1))
        .withValue(clampDouble(value ?? from.value, 0, 1));
    _put = next;
    widget.onChanged(next);
  }

  void _changeAt(Offset position, Size size) {
    if (size.isEmpty) return;
    _change(
      saturation: position.dx / size.width,
      value: 1 - position.dy / size.height,
    );
  }

  void _move(TraversalDirection direction, double by) {
    final HSVColor(:saturation, :value) = _color;
    switch (direction) {
      case TraversalDirection.left:
        _change(saturation: saturation - by);
      case TraversalDirection.right:
        _change(saturation: saturation + by);
      case TraversalDirection.up:
        _change(value: value + by);
      case TraversalDirection.down:
        _change(value: value - by);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _color;
    return Semantics(
      label: "Saturation and brightness",
      value:
          "Saturation ${(color.saturation * 100).round()} percent, "
          "brightness ${(color.value * 100).round()} percent",
      enabled: widget.enabled,
      focusable: true,
      child: FocusBlock(
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        onMove: (direction) => _move(
          direction,
          HeldCommands.biggerSteps.isHeld ? _biggerStep : _step,
        ),
        onMoveFinely: (direction) => _move(direction, _finerStep),
        shortcuts: [
          for (final (command, change) in [
            (
              FieldCommands.bigStepUp,
              () => _move(TraversalDirection.up, _biggerStep),
            ),
            (
              FieldCommands.bigStepDown,
              () => _move(TraversalDirection.down, _biggerStep),
            ),
            (FieldCommands.first, () => _change(saturation: 0)),
            (FieldCommands.last, () => _change(saturation: 1)),
          ])
            ActionShortcut(
              command: command,
              priority: 0,
              show: false,
              onInvoke: (_) => change(),
            ),
        ],
        builder: (context, focus, enter) => LayoutBuilder(
          builder: (context, constraints) {
            void goTo(Offset position) {
              enter();
              _changeAt(position, constraints.biggest);
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanDown: (details) => _pressedAt = details.localPosition,
              onTapDown: (details) => goTo(details.localPosition),
              onPanStart: (details) => goTo(details.localPosition),
              onPanUpdate: (details) =>
                  _changeAt(details.localPosition, constraints.biggest),
              child: ControlDetector(
                highlighted: focus == BlockFocus.inside,
                // A quick click ends here, before the tap around it is told.
                onPressed: widget.enabled ? () => goTo(_pressedAt) : null,
                builder: (context, touch) => CustomPaint(
                  painter: _ColorAreaPainter(color: color, touch: touch),
                  child: const SizedBox.expand(),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ColorAreaPainter extends CustomPainter {
  const _ColorAreaPainter({required this.color, required this.touch});

  final HSVColor color;
  final ControlTouch touch;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(bounds, const Radius.circular(10));
    final hue = HSVColor.fromAHSV(1, color.hue, 1, 1).toColor();
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRect(bounds, Paint()..color = hue)
      ..drawRect(
        bounds,
        Paint()
          ..shader = const LinearGradient(
            colors: [Colors.white, Color(0x00FFFFFF)],
          ).createShader(bounds),
      )
      ..drawRect(
        bounds,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Colors.black],
          ).createShader(bounds),
      )
      ..restore();
    const radius = 10.0;
    final center = Offset(
      (color.saturation * size.width).clamp(radius, size.width - radius),
      ((1 - color.value) * size.height).clamp(radius, size.height - radius),
    );
    final piece = RRect.fromRectAndRadius(
      Rect.fromCircle(center: center, radius: radius),
      const Radius.circular(radius),
    );
    final lift = paintPiece(
      canvas,
      piece,
      color: Colors.white,
      popped: touch.popped,
      pressed: touch.press,
    );
    canvas.drawCircle(
      center.translate(0, lift),
      radius - 3,
      Paint()..color = color.toColor(),
    );
  }

  @override
  bool shouldRepaint(_ColorAreaPainter old) => true;
}
