part of "../portable_presentation_renderer.dart";

final class _AuthoredReorderTarget {
  const _AuthoredReorderTarget({
    required this.containing,
    required this.item,
    required this.items,
    required this.index,
  });

  final skir.BindingRef containing;
  final skir.ItemId item;
  final List<skir.ListItem> items;
  final int index;
}

final class _AuthoredReorderHandle extends StatefulWidget {
  const _AuthoredReorderHandle({
    required this.index,
    required this.label,
    required this.enabled,
    required this.canMoveEarlier,
    required this.canMoveLater,
    required this.onMoveEarlier,
    required this.onMoveLater,
    this.icon,
  });

  final Widget? icon;
  final int index;
  final String label;
  final bool enabled;
  final bool canMoveEarlier;
  final bool canMoveLater;
  final VoidCallback onMoveEarlier;
  final VoidCallback onMoveLater;

  @override
  State<_AuthoredReorderHandle> createState() => _AuthoredReorderHandleState();
}

final class _AuthoredReorderHandleState extends State<_AuthoredReorderHandle> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RegisteredActionShortcuts(
    shortcuts: [
      if (widget.enabled) ...[
        ActionShortcut(
          command: FieldCommands.moveEarlier,
          priority: 0,
          onInvoke: (_) {
            if (widget.canMoveEarlier) widget.onMoveEarlier();
          },
        ),
        ActionShortcut(
          command: FieldCommands.moveLater,
          priority: 0,
          onInvoke: (_) {
            if (widget.canMoveLater) widget.onMoveLater();
          },
        ),
      ],
    ],
    child: FocusableActionDetector(
      focusNode: _focusNode,
      enabled: widget.enabled,
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      child: Tooltip(
        message: widget.label,
        child: ReorderableDragStartListener(
          index: widget.index,
          enabled: widget.enabled,
          child: Listener(
            // Drag recognition can beat a tap callback. Transfer focus before
            // the row and any editable selection anchor enter the drag overlay.
            onPointerDown: widget.enabled
                ? (_) => _focusNode.requestFocus()
                : null,
            child: GestureDetector(
              onTap: widget.enabled ? _focusNode.requestFocus : null,
              child: MouseRegion(
                cursor: widget.enabled
                    ? SystemMouseCursors.grab
                    : MouseCursor.defer,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: _focused
                          ? Theme.of(context).colorScheme.primary
                          : context.colors.surface.withValues(alpha: 0),
                      width: 2,
                    ),
                    borderRadius: context.shapes.smallBorderRadius,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 5,
                    ),
                    child:
                        widget.icon ??
                        Icon(
                          Icons.drag_indicator_rounded,
                          size: 18,
                          color: widget.enabled
                              ? Surface.secondaryForegroundOf(context)
                              : Theme.of(context).disabledColor,
                          semanticLabel: widget.label,
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
