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
      child: InkWell(
        onTap: enabled ? onPressed : null,
        borderRadius: context.shapes.mediumBorderRadius,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Checkerboard(
            borderRadius: context.shapes.mediumBorderRadius,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                borderRadius: context.shapes.mediumBorderRadius,
                border: Border.all(
                  color: focused
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.outline,
                  width: focused ? 3 : 1,
                ),
              ),
            ),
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
