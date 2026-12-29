import "package:typewriter_panel/typewriter_panel.dart";

/// Answers a [Command] wherever the keyboard focus is until it is disposed, for
/// a gesture that outlives the widget it began on.
///
/// It also answers while a person holds a key that changes the gesture.
final class CommandPress {
  CommandPress(Command command, {required this.onPressed})
    : _chords = [
        for (final chord in (command.keys as FixedKeys).chords)
          chord.alsoWith({...HeldKey.values}),
      ] {
    HardwareKeyboard.instance.addHandler(_answer);
  }

  final List<KeyChord> _chords;
  final VoidCallback onPressed;

  bool _answer(KeyEvent event) {
    if (!_chords.any((chord) => chord.accepts(event))) return false;
    onPressed();
    return true;
  }

  void dispose() => HardwareKeyboard.instance.removeHandler(_answer);
}
