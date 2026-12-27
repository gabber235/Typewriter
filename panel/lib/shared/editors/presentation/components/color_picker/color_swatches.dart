import "package:typewriter_panel/typewriter_panel.dart";

/// Displays selectable colors with optional removal and reordering actions.
///
/// The caller owns [colors]. Selection, deletion, and reordering are reported
/// through their callbacks. The grid also exposes arrow key navigation, Enter
/// or Space selection, Delete removal, and reordering with
/// [FieldCommands.moveEarlier] and [FieldCommands.moveLater].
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
  final _focusNode = FocusNode();
  var _focusedIndex = 0;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _moveFocus(int index) {
    if (widget.colors.isEmpty) return;
    setState(() => _focusedIndex = index.clamp(0, widget.colors.length - 1));
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event, int columns) {
    if (event is! KeyDownEvent || widget.colors.isEmpty) {
      return KeyEventResult.ignored;
    }
    if (ItemCommands.activate.read(event) != null) {
      if (widget.enabled) widget.onSelected(widget.colors[_focusedIndex]);
    } else if (FieldCommands.changeValue.read(event)?.argument
        case final TraversalDirection direction) {
      _moveFocus(
        _focusedIndex +
            switch (direction) {
              TraversalDirection.left => -1,
              TraversalDirection.right => 1,
              TraversalDirection.up => -columns,
              TraversalDirection.down => columns,
            },
      );
    } else if (FieldCommands.first.read(event) != null) {
      _moveFocus(0);
    } else if (FieldCommands.last.read(event) != null) {
      _moveFocus(widget.colors.length - 1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _remove() {
    widget.onRemoved!(widget.colors[_focusedIndex]);
    _moveFocus(_focusedIndex - 1);
  }

  void _reorder(int from, int to) {
    if (to < 0 || to >= widget.colors.length) return;
    final reordered = [...widget.colors];
    reordered.insert(to, reordered.removeAt(from));
    widget.onReordered!(reordered);
    _moveFocus(to);
  }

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
              focused: _focusNode.hasFocus && index == _focusedIndex,
              enabled: widget.enabled,
              onPressed: () {
                _moveFocus(index);
                _focusNode.requestFocus();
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
        final child = widget.onReordered == null
            ? grid(children)
            : ReorderableBuilder<int>(
                enableDraggable: widget.enabled,
                longPressDelay: const Duration(milliseconds: 180),
                onReorder: (reorder) =>
                    widget.onReordered!(reorder(widget.colors)),
                builder: grid,
                children: children,
              );
        return Semantics(
          label: widget.label,
          container: true,
          explicitChildNodes: true,
          child: RegisteredActionShortcuts(
            shortcuts: [
              if (widget.enabled && widget.onRemoved != null)
                ActionShortcut(
                  command: ItemCommands.delete,
                  priority: 0,
                  onInvoke: (_) => _remove(),
                ),
              if (widget.enabled && widget.onReordered != null) ...[
                ActionShortcut(
                  command: FieldCommands.moveEarlier,
                  priority: 0,
                  onInvoke: (_) => _reorder(_focusedIndex, _focusedIndex - 1),
                ),
                ActionShortcut(
                  command: FieldCommands.moveLater,
                  priority: 0,
                  onInvoke: (_) => _reorder(_focusedIndex, _focusedIndex + 1),
                ),
              ],
            ],
            child: Focus(
              focusNode: _focusNode,
              onFocusChange: (_) => setState(() {}),
              onKeyEvent: (node, event) => _handleKey(node, event, columns),
              child: child,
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
    required this.focused,
    required this.enabled,
    required this.onPressed,
    this.onRemoved,
    this.onMoveEarlier,
    this.onMoveLater,
    super.key,
  });

  final Color color;
  final bool focused;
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
        highlighted: focused,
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
