import "package:typewriter_panel/typewriter_panel.dart";

enum GraphDragPhase { ready, dragging, claimed, retired }

/// Owns one offered gesture's hover and acceptance authority.
///
/// Once it [start]ed it follows its own pointer, and lives until that is let go
/// or a person presses Escape. What it was taken from may scroll away, close or
/// leave with its page meanwhile, as nothing of the drag depends on it.
///
/// Retired observations remain safe to read and cannot acquire listeners.
final class GraphDragPayload<T extends GraphDragData> extends ChangeNotifier {
  GraphDragPayload({required this.value});

  final T value;
  GraphDragPhase _phase = GraphDragPhase.ready;
  bool _pending = false;
  bool _disposed = false;
  int? _finger;

  /// The last global pointer position of the drag. Drop targets read it instead
  /// of the avatar position, which follows the grab point.
  Offset? get pointer => _at.value;
  set pointer(Offset? at) => _at.value = at;

  /// The [pointer] for who follows it.
  ValueListenable<Offset?> get at => _at;
  final _at = ValueNotifier<Offset?>(null);

  /// How far the pointer is from the corner of what shows in the hand.
  Offset anchor = Offset.zero;

  /// Where on the element a person took hold, from 0 to 1 on each side. The
  /// middle for what is held as something else than the element itself.
  Offset grip = const Offset(0.5, 0.5);

  GraphDragPhase get phase => _phase;
  bool get canHover => _phase == GraphDragPhase.ready || isDragging;
  bool get isDragging => _phase == GraphDragPhase.dragging;

  /// Whether a graph shows the element itself where the pointer is, so nothing
  /// else has to.
  bool get onGraph => _onGraph && isDragging && _aside == Offset.zero;

  /// Whether a graph has the element where the pointer is. What shows in the
  /// hand may still be on its way back to there.
  bool get overGraph => _onGraph && isDragging;
  bool _onGraph = false;
  set onGraph(bool shows) {
    if (shows == _onGraph) return;
    _onGraph = shows;
    _publish();
  }

  /// How far what shows in the hand is from where the hand has it, to leave
  /// what is below the pointer free to read.
  Offset get aside => _aside;
  Offset _aside = Offset.zero;
  set aside(Offset by) {
    final back = _aside != Offset.zero && by == Offset.zero;
    _aside = by;
    if (back && _onGraph) _publish();
  }

  /// Begins the drag of [finger], the pointer that holds it.
  bool start({required int finger}) {
    if (_phase != GraphDragPhase.ready) return false;
    _phase = GraphDragPhase.dragging;
    _finger = finger;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_follow);
    HardwareKeyboard.instance.addHandler(_escape);
    _publish();
    return true;
  }

  void _follow(PointerEvent event) {
    if (event.pointer != _finger) return;
    if (event is PointerMoveEvent) pointer = event.position;
    // Whoever takes it heard of this before.
    if (event is PointerUpEvent || event is PointerCancelEvent) retire();
  }

  bool _escape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    retire();
    return true;
  }

  /// Transfers acceptance once to the target's operation continuation.
  /// Later pointer completion cannot revoke work already accepted here.
  bool claim() {
    if (!isDragging) return false;
    _phase = GraphDragPhase.claimed;
    _publish();
    return true;
  }

  void retire() => dispose();

  void _publish() {
    if (_pending || _disposed) return;
    _pending = true;
    // Coalesce active phase changes. Disposal publishes retirement itself.
    scheduleMicrotask(() {
      _pending = false;
      if (_disposed || _phase == GraphDragPhase.retired) return;
      notifyListeners();
    });
  }

  @override
  void addListener(VoidCallback listener) {
    if (_phase != GraphDragPhase.retired) super.addListener(listener);
  }

  /// Revokes authority immediately, then publishes retirement before cleanup.
  /// Existing avatars may still read this payload or remove their listeners.
  @override
  void dispose() {
    if (_phase == GraphDragPhase.retired) return;
    _phase = GraphDragPhase.retired;
    if (_finger != null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_follow);
      HardwareKeyboard.instance.removeHandler(_escape);
      _finger = null;
    }
    // The terminal callback owns both notification and notifier disposal.
    // It runs after source tree disposal and any active listener traversal.
    scheduleMicrotask(() {
      notifyListeners();
      _disposed = true;
      super.dispose();
    });
  }
}
