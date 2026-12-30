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

  /// Makes the repeats of these keys press nothing until each of them came up,
  /// wherever the focus goes and also after [dispose]. For a press that acted.
  void spend() => _SpentKeys({..._keys});

  void dispose() => HardwareKeyboard.instance.removeHandler(_follow);
}

/// Keys that are still down after what they pressed is over.
final class _SpentKeys {
  _SpentKeys(this._keys) {
    // Before the focus, which may be on something else by now.
    FocusManager.instance.addEarlyKeyEventHandler(_swallow);
  }

  final Set<PhysicalKeyboardKey> _keys;

  KeyEventResult _swallow(KeyEvent event) {
    if (!_keys.contains(event.physicalKey)) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    // A new press means the release went to another window.
    _keys.remove(event.physicalKey);
    if (_keys.isEmpty) {
      FocusManager.instance.removeEarlyKeyEventHandler(_swallow);
    }
    return KeyEventResult.ignored;
  }
}
