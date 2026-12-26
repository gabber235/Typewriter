import "package:typewriter_panel/typewriter_panel.dart";

/// Whether the current platform is an Apple platform (macOS or iOS).
bool get isApple =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Whether a click counts as a secondary click because Control is held, as it
/// does on Apple platforms.
bool get isControlClick =>
    isApple && HardwareKeyboard.instance.isControlPressed;
