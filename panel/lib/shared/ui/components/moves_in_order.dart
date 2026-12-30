import "package:typewriter_panel/typewriter_panel.dart";

/// Moves [child], which is at [index] of [count] in an order, with the keys.
class MovesInOrder extends StatelessWidget {
  const MovesInOrder({
    required this.index,
    required this.count,
    required this.onMove,
    required this.child,
    super.key,
  });

  final int index;
  final int count;

  /// Null while the order is fixed.
  final void Function(int from, int to)? onMove;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final move = onMove;
    return RegisteredActionShortcuts(
      shortcuts: [
        if (move != null && count > 1) ...[
          ActionShortcut(
            command: FieldCommands.moveEarlier,
            priority: 0,
            onInvoke: (_) {
              if (index > 0) move(index, index - 1);
            },
          ),
          ActionShortcut(
            command: FieldCommands.moveLater,
            priority: 0,
            onInvoke: (_) {
              if (index < count - 1) move(index, index + 1);
            },
          ),
        ],
      ],
      child: child,
    );
  }
}
