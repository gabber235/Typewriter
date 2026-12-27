import "package:typewriter_panel/typewriter_panel.dart";

/// The key press that runs an action right now, followed until a person lets
/// go of it, for an action that takes as long as its key is held.
final class HeldPress {
  HeldPress._(this._keys, this._onReleased) {
    HardwareKeyboard.instance.addHandler(_follow);
  }

  /// Follows the keys that are down now, or returns null when there are none,
  /// such as when a phone's keyboard sent the press.
  static HeldPress? now({required VoidCallback onReleased}) {
    final keys = {...HardwareKeyboard.instance.physicalKeysPressed};
    return keys.isEmpty ? null : HeldPress._(keys, onReleased);
  }

  final Set<PhysicalKeyboardKey> _keys;
  final VoidCallback _onReleased;

  bool _follow(KeyEvent event) {
    if (event is KeyUpEvent && _keys.contains(event.physicalKey)) {
      _onReleased();
    }
    return false;
  }

  void dispose() => HardwareKeyboard.instance.removeHandler(_follow);
}
