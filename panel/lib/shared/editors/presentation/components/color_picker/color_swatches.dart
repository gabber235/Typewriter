import "package:typewriter_panel/typewriter_panel.dart";

/// Shows colors to pick from, which a person may also remove and reorder.
///
/// The caller owns [colors] and hears of every change. Each color is a control
/// of its own, so the keyboard moves through them, and on to what is around
/// them, as it does everywhere.
class ColorSwatchGrid extends StatefulWidget {
  const ColorSwatchGrid({
    required this.label,
    required this.colors,
    required this.onSelected,
    this.onRemoved,
    this.onReordered,
    this.enabled = true,
    super.key,
  });

  final String label;
  final List<int> colors;
  final ValueChanged<int> onSelected;
  final ValueChanged<int>? onRemoved;
  final ValueChanged<List<int>>? onReordered;
  final bool enabled;

  @override
  State<ColorSwatchGrid> createState() => _ColorSwatchGridState();
}

class _ColorSwatchGridState extends State<ColorSwatchGrid> {
  /// Kept here, so the keyboard stays on a color that moves to another place.
  final _nodes = <int, FocusNode>{};

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _nodeOf(int argb) =>
      _nodes[argb] ??= FocusNode(debugLabel: "Color swatch");

  void _goTo(int index) => _nodeOf(widget.colors[index]).requestFocus();

  /// The color the keyboard is on.
  int get _current =>
      widget.colors.indexWhere((argb) => _nodes[argb]?.hasFocus ?? false);

  void _remove() {
    final index = _current;
    if (index < 0) return;
    if (widget.colors.length > 1) _goTo(index > 0 ? index - 1 : 1);
    widget.onRemoved!(widget.colors[index]);
  }

  void _reorder(int from, int to) {
    if (from < 0 || to < 0 || to >= widget.colors.length) return;
    final reordered = [...widget.colors];
    reordered.insert(to, reordered.removeAt(from));
    widget.onReordered!(reordered);
  }

  List<ActionShortcut> get _shortcuts => [
    for (final (command, act) in [
      (FieldCommands.first, () => _goTo(0)),
      (FieldCommands.last, () => _goTo(widget.colors.length - 1)),
    ])
      ActionShortcut(
        command: command,
        priority: 0,
        show: false,
        onInvoke: (_) => act(),
      ),
    if (widget.enabled && widget.onRemoved != null)
      ActionShortcut(
        command: ItemCommands.delete,
        label: "Remove color",
        priority: 0,
        onInvoke: (_) => _remove(),
      ),
    if (widget.enabled && widget.onReordered != null) ...[
      ActionShortcut(
        command: FieldCommands.moveEarlier,
        priority: 0,
        onInvoke: (_) => _reorder(_current, _current - 1),
      ),
      ActionShortcut(
        command: FieldCommands.moveLater,
        priority: 0,
        onInvoke: (_) => _reorder(_current, _current + 1),
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    if (widget.colors.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 40).floor().clamp(1, 8);
        final children = [
          for (final (index, argb) in widget.colors.indexed)
            _ColorSwatch(
              key: ValueKey(
                argb.toUnsigned(32).toRadixString(16).padLeft(8, "0"),
              ),
              color: Color(argb),
              focusNode: _nodeOf(argb),
              enabled: widget.enabled,
              onPressed: () {
                _nodeOf(argb).requestFocus();
                widget.onSelected(argb);
              },
              onRemoved: widget.onRemoved == null
                  ? null
                  : () => widget.onRemoved!(argb),
              onMoveEarlier: widget.onReordered == null || index == 0
                  ? null
                  : () => _reorder(index, index - 1),
              onMoveLater:
                  widget.onReordered == null ||
                      index == widget.colors.length - 1
                  ? null
                  : () => _reorder(index, index + 1),
            ),
        ];
        Widget grid(List<Widget> values) => GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: context.spacing.space1,
          crossAxisSpacing: context.spacing.space1,
          children: values,
        );
        return Semantics(
          label: widget.label,
          container: true,
          explicitChildNodes: true,
          child: ManagedActionSet(
            shortcuts: _shortcuts,
            child: widget.onReordered == null
                ? grid(children)
                : ReorderableBuilder<int>(
                    enableDraggable: widget.enabled,
                    longPressDelay: const Duration(milliseconds: 180),
                    onReorder: (reorder) =>
                        widget.onReordered!(reorder(widget.colors)),
                    builder: grid,
                    children: children,
                  ),
          ),
        );
      },
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.focusNode,
    required this.enabled,
    required this.onPressed,
    this.onRemoved,
    this.onMoveEarlier,
    this.onMoveLater,
    super.key,
  });

  final Color color;
  final FocusNode focusNode;
  final bool enabled;
  final VoidCallback onPressed;
  final VoidCallback? onRemoved;
  final VoidCallback? onMoveEarlier;
  final VoidCallback? onMoveLater;

  @override
  Widget build(BuildContext context) {
    final hex = color.formatHex(includeAlpha: true);
    final swatch = Semantics(
      button: true,
      label: "Color $hex",
      enabled: enabled,
      onTap: enabled ? onPressed : null,
      child: ControlDetector(
        focusNode: focusNode,
        tooltip: hex,
        onPressed: enabled ? onPressed : null,
        builder: (context, touch) => Padding(
          padding: EdgeInsets.all(context.spacing.space1),
          child: CustomPaint(
            painter: _SwatchPainter(
              color: color,
              touch: touch,
              ring: context.colors.focusRing,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    if (onRemoved == null) return swatch;
    return ContextMenuRegion(
      items: [
        MenuItem(label: "Apply", onPressed: enabled ? onPressed : null),
        MenuItem(
          label: "Move earlier",
          onPressed: enabled ? onMoveEarlier : null,
        ),
        MenuItem(label: "Move later", onPressed: enabled ? onMoveLater : null),
        MenuItem(label: "Remove", onPressed: enabled ? onRemoved : null),
      ],
      child: swatch,
    );
  }
}

final class _SwatchPainter extends CustomPainter {
  const _SwatchPainter({
    required this.color,
    required this.touch,
    required this.ring,
  });

  final Color color;
  final ControlTouch touch;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(7),
    );
    final solid = color.withValues(alpha: 1);
    final lift = paintPiece(
      canvas,
      shape,
      color: color.a == 1 ? solid : Colors.white,
      popped: touch.popped,
      pressed: touch.press,
    );
    if (color.a < 1) {
      // One half shows the color itself, the other how much shows through.
      canvas
        ..save()
        ..translate(0, lift)
        ..clipRRect(shape);
      paintCheckers(canvas, Offset.zero & size);
      canvas
        ..drawRect(Offset.zero & size, Paint()..color = color)
        ..drawPath(
          Path()
            ..lineTo(size.width, 0)
            ..lineTo(0, size.height)
            ..close(),
          Paint()..color = solid,
        )
        ..restore();
    }
    if (touch.ring) paintRing(canvas, shape, ring, gap: 2);
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => true;
}
