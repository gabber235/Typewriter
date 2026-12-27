import "package:typewriter_panel/typewriter_panel.dart";

/// Whether the current platform is an Apple platform (macOS or iOS).
bool get isApple =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Whether a click counts as a secondary click because Control is held, as it
/// does on Apple platforms.
bool get isControlClick =>
    isApple && HardwareKeyboard.instance.isControlPressed;

/// Whether a held Control, Alt or Command makes a key press part of a
/// combination, so that it does not type a character.
bool get isCombinationHeld {
  final HardwareKeyboard(:isMetaPressed, :isControlPressed, :isAltPressed) =
      HardwareKeyboard.instance;
  return isMetaPressed || isControlPressed || isAltPressed;
}

extension ModifierKeyEvent on KeyEvent {
  /// Whether this is Shift, Control, Alt or Command itself, which does nothing
  /// until another key joins it.
  bool get isModifier => logicalKey.synonyms.isNotEmpty;
}
