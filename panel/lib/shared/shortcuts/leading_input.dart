import "package:typewriter_panel/typewriter_panel.dart";

/// Whether a person used the keyboard last, and not the mouse or a finger.
///
/// Flutter's highlight mode cannot tell, since it stays on the keyboard while
/// the mouse only moves. Holding Shift for a click does not count as a key.
abstract final class LeadingInput {
  static bool get isKeyboard => _isKeyboard;
  static bool _isKeyboard = false;

  static final _modifiers = {
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.meta,
  };

  static void watch() {
    HardwareKeyboard.instance.addHandler(_keyMoved);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointerMoved);
  }

  static void unwatch() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointerMoved);
    HardwareKeyboard.instance.removeHandler(_keyMoved);
    _isKeyboard = false;
  }

  static bool _keyMoved(KeyEvent event) {
    final modifies = event.logicalKey.synonyms.any(_modifiers.contains);
    if (event is! KeyUpEvent && !modifies) _isKeyboard = true;
    return false;
  }

  static void _pointerMoved(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerHoverEvent) {
      _isKeyboard = false;
    }
  }
}
