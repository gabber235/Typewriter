import "package:typewriter_panel/typewriter_panel.dart";

/// Lets the mouse take hold of what [child] shows and move it: by a drag with
/// the right or the middle button, and with the left one while
/// [HeldCommands.moveView] is held.
///
/// It starts anywhere, also on something that has a drag of its own. A right
/// click that stays in place still belongs to what is under it. Fingers and a
/// trackpad are left to [child].
class MovesByHand extends HookWidget {
  const MovesByHand({
    required this.onMove,
    required this.child,
    this.onLetGo,
    super.key,
  });

  /// Receives how far the hand went since the last time.
  final ValueChanged<Offset> onMove;

  /// Receives how fast the hand was when it let go, in pixels per second.
  final ValueChanged<Offset>? onLetGo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final moves = useState(false);
    final ready = useState(HeldCommands.moveView.isHeld);
    useHeldChange(() => ready.value = HeldCommands.moveView.isHeld);
    final hand = useMemoized(_HandRecognizer.new);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        RawGestureDetector(
          excludeFromSemantics: true,
          gestures: {
            _HandRecognizer:
                GestureRecognizerFactoryWithHandlers<_HandRecognizer>(
                  () => hand,
                  (hand) => hand
                    ..dragStartBehavior = DragStartBehavior.down
                    ..onStart = ((_) => moves.value = true)
                    ..onUpdate = ((move) => onMove(move.delta))
                    ..onEnd = (end) {
                      moves.value = false;
                      onLetGo?.call(end.velocity.pixelsPerSecond);
                    }
                    ..onCancel = (() => moves.value = false),
                ),
          },
          child: Listener(onPointerMove: hand.goes, child: child),
        ),
        Positioned.fill(
          child: MouseRegion(
            opaque: false,
            hitTestBehavior: HitTestBehavior.translucent,
            cursor: moves.value
                ? SystemMouseCursors.grabbing
                : ready.value
                ? SystemMouseCursors.grab
                : MouseCursor.defer,
          ),
        ),
      ],
    );
  }
}

class _HandRecognizer extends PanGestureRecognizer {
  _HandRecognizer()
    : super(
        supportedDevices: const {PointerDeviceKind.mouse},
        allowedButtonsFilter: _moves,
      );

  static bool _moves(int buttons) => switch (buttons) {
    kSecondaryButton || kMiddleMouseButton => true,
    kPrimaryButton => HeldCommands.moveView.isHeld,
    _ => false,
  };

  PointerDownEvent? _click;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    // A right click may still be one, so it waits until the hand moves.
    if (event.buttons == kSecondaryButton) {
      _click = event;
    } else {
      this.resolve(GestureDisposition.accepted);
    }
  }

  /// Takes the pointer once it moved. This runs before any recognizer sees the
  /// move, or one below, which takes every button, would have it first.
  void goes(PointerMoveEvent move) {
    final click = _click;
    if (click == null || move.pointer != click.pointer) return;
    final moved = (move.position - click.position).distance;
    if (moved < kPrecisePointerPanSlop) return;
    _click = null;
    this.resolve(GestureDisposition.accepted);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _click = null;
    super.didStopTrackingLastPointer(pointer);
  }
}
